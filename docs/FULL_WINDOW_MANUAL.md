# Full-window visual presentation (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`, `make verify` and CI never run the wizard. Deterministic structure
checks live in `tests/helper/full-window-wizard.test.mjs`.

## 1. Purpose

`make real-full-window` proves that all nine underscoreless canvas methods emit
bounded 960×540 `presentation = 'background'` PNG frames from the hidden page
and stop cleanly. `make real-engine-hydra` proves Hydra's real WebGL frames
reach the Lua inline and background renderer with a fake image backend.
Neither can prove what a human sees on a real terminal: whether the
negative-z-index `vim.ui.img` frame actually appears behind readable Neovim
text, how switching or stopping feels, and whether terminal rendering stays
responsive. This walk closes that boundary (ADR-0068).

The wizard never installs, downloads or builds anything. It opens an isolated
dev session on a generated `.strudel` buffer with numbered steps and repeatable
commands embedded as comments, so instructions survive Neovim's alternate
screen.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic/real checks and health wording |
| T2 | piano and grid | 5 | `pianoroll`, `punchcard`, `wordfall`, `spiral`, `pitchwheel` |
| T3 | analyser and animate | 4 | `scope`, `fscope`, `spectrum`, `animate` |
| T4 | composition and Hydra | 3 | global call, inline separation, Hydra background |
| T5 | lifecycle | 3 | stop, method switch, visual toggle |
| STRESS | stress | 1 | rapid edits and re-evaluations across methods |

Total: **18 cases**, complexity 1–18. The deterministic spec asserts tier
order, increasing steps inside a tier, strictly increasing complexity across
the walk, and that STRESS runs last. Do not skip ahead.

## 3. Prerequisites (explicit, one-time)

1. Run `make install-runtime` once and make a local Chromium available.
2. Install `strudel-lsp-server@1.7.0` via `:StrdlBootstrap`; clear any
   `:checkhealth strdl` WARN before starting.
3. Use Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal (in tmux,
   `set -g allow-passthrough on`). Background frames are `vim.ui.img`-only;
   there is no text fallback (ADR-0044/0068).
4. FW001–FW002 need no audio device; later cases need a working local audio
   output to see analyser-driven visuals (`scope`, `fscope`, `spectrum`).

A missing terminal image protocol, audio device or browser is an environment
`skip`, not a plugin failure. A background frame covering text unreadably, a
stale ghost frame, a frozen editor, or frames continuing after stop/panic is a
real `fail`.

## 4. Procedure

From the repository root:

```sh
make full-window-wizard
```

Case details print before and after each launch because the alternate screen
can erase the first print. FW001 runs its focused shell command with inherited
output; FW002–FW018 open an isolated dev session on the generated case buffer
with `STRDL_SESSION_FILE` and `STRDL_ROOT`.

Useful flags:

```sh
node scripts/full-window-wizard.mjs --list
node scripts/full-window-wizard.mjs --only FW014 --run
node scripts/full-window-wizard.mjs --tier T2 --run
make full-window-wizard ARGS='--resume'
node scripts/full-window-wizard.mjs --resume --run
node scripts/full-window-wizard.mjs --no-launch --results /tmp/opencode/fw.jsonl --run
```

`--run` requires a TTY. `--no-launch` repeats case details without launching
Neovim. Through Make, pass wizard flags in `ARGS='...'`; a trailing flag after
the target (such as `make full-window-wizard --resume`) is parsed by `make`
itself and never reaches the wizard.

## 5. Response protocol

At each case: `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures and skips ask for a short reason; `q` stops early and keeps recorded
results.

## 6. Result contract

Each verdict appends one JSON line to a local timestamped file under
`tests/fixtures/full-window-wizard/results/` (or `--results`):

```json
{"version":"strdl/full-window-wizard/1","at":"2026-12-23T00:00:00.000Z","case_id":"FW003-pianoroll","status":"pass"}
```

`--resume` reads the latest log (or `--results`) and skips ids with
`status: "pass"`. Logs are local operator evidence and never gate CI.

## 7. Triage

| Observation | Likely cause | Action |
| --- | --- | --- |
| No background frame | `:StrdlVisual off`, missing `vim.ui.img`/Kitty, or no LSP/runtime | Check `:checkhealth strdl`, `:StrdlVisual on`, terminal passthrough; `skip` for environment limits |
| No motion and no audio | consent not granted, hidden AudioContext closed, or no pattern started | Check `:StrdlGo` notice, `:StrdlHealth` consent, `:StrdlLogs` (`session_not_ready`, `audio_init_failed`); `skip` only for a missing audio device, otherwise `fail` |
| Next cycle pops in all at once | haps queried on integer cycles instead of continuous time | `fail` with method and timing; check `punchcardVisibleHaps` sliding window |
| Notes leave left edge in steps, not pixel by pixel | default `visual.image.fps = 12` (~20px/frame at 960px) | Record `note` citing ADR-0068/R-131; `visual.image.fps` is tunable locally |
| Background hides text | terminal `zindex` semantics differ | `fail` with terminal name/version and ADR-0060/0068 note |
| Stale ghost after switching methods or stop | teardown or cache key regression | `fail` with the exact edit/eval sequence |
| `scope`/`spectrum` flat with audio playing | silence gate, audio consent, or missing `.analyze(1)` attachment | Check `:StrdlEnableAudio`, `:StrdlLogs` for `sample_maps_network` / `full_window_paint_error`, and `attachFullWindowAnalyser` wiring |
| Right edge of `scope` flickers | trigger-aligned samples divided by total count | `fail` with method and timing; check `scopeGeometry` full-width span |
| Stale background after stop or method switch | background cache key not cleared | `fail` with exact command sequence; check `clear_backgrounds` wiring |
| Hydra background missing | `initHydra` not called, background not selected, or WebGL unavailable | Call `await initHydra({ detectAudio: false })` first, check `make real-engine-hydra`, `skip` if WebGL unavailable |

Related: [`USER_MANUAL.md`](USER_MANUAL.md) §8,
[`ADR-0068`](adr/0068-full-window-draw-background.md).
