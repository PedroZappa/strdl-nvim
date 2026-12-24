# Inline spectrum waterfall walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns tiers, prerequisites, response protocol, result contract and
triage. It is **not** a required gate: `tests/run.sh`, `make check`,
`make verify` and CI never run it. Deterministic structure checks live in
`tests/helper/spectrum-waterfall-wizard.test.mjs`; live waterfall evidence
comes from `make real-spectrum-waterfall`.

## Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic gate and silent baseline frame |
| T2 | speed and no-ops | 2 | horizontal scroll and upstream `Kx` no-op keys |
| T3 | colour and multiple calls | 2 | dB window, tint, independent histories |
| STRESS | stress | 1 | four spectra, rapid eval and clean teardown |

Total: **7 cases**, complexity 1–7. Tiers escalate in order; do not skip ahead.
A failure in an early tier makes later results hard to interpret.

## Prerequisites (explicit, one-time)

1. Neovim 0.13+ with `vim.ui.img` support and a Kitty-protocol terminal.
   Inside tmux, `set -g allow-passthrough on` is required.
2. Local helper dependencies and vendored Strudel assets; run
   `:StrdlBootstrap` or `make install-runtime` only with explicit approval.
3. A local Chromium executable discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Audio consent for T2 onward: the wizard opens a dev session where you run
   `:StrdlEnableAudio` before `:StrdlEval`. The T1 baseline case stays
   refresh-only with no audio grant.

Confirm the setup with `:checkhealth strdl`. A missing image backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression.

## Procedure

From the repository root:

```sh
make spectrum-waterfall-wizard
```

or directly:

```sh
node scripts/spectrum-waterfall-wizard.mjs --run
```

Useful flags:

```sh
node scripts/spectrum-waterfall-wizard.mjs --list
make spectrum-waterfall-wizard ARGS='--only SW003 --resume'
node scripts/spectrum-waterfall-wizard.mjs --tier T2 --run
```

`--run` requires a TTY. `--no-launch` repeats case details without launching
Neovim. Through Make, pass wizard flags in `ARGS='...'`; a trailing flag after
the target is parsed by `make` itself and never reaches the wizard.

SW001 runs shell commands with inherited output. The other cases open an
isolated dev session on the generated `.strudel` fixture with
`STRDL_SESSION_FILE` and `STRDL_ROOT`. Case details print before and after
each launch because Neovim's alternate screen can erase the first print.

## Response protocol

At each case: `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures and skips ask for a short reason; `q` stops early and keeps results
already recorded.

## Result contract

Verdicts append one JSON line per case under
`tests/fixtures/spectrum-waterfall-wizard/results/<timestamp>.jsonl` (or
`--results`):

```json
{"version":"strdl/spectrum-waterfall-wizard/1","at":"2026-12-24T00:00:00.000Z","case_id":"SW003-speed-scroll","status":"pass"}
```

`--resume` reads the latest log (or `--results`) and skips ids with
`status: "pass"`. Logs are local operator evidence and never gate CI.

## Triage

| Symptom | Likely boundary |
| --- | --- |
| flat baseline after `:StrdlEnableAudio` + `:StrdlEval` | audio consent or muted Chromium; check `:StrdlLogs` |
| columns appear but never scroll | `persist` canvas or `speed` parsing; check `spectrum-waterfall.mjs` |
| `thickness`/`smear` change the frame | divergence from pinned `Kx`; check `real-spectrum-waterfall` |
| two calls move in lockstep | analyser id or persistent canvas key collision |
| visual missing, other widgets fine | `vim.ui.img` backend or inline image gate (`:StrdlVisual on`) |
