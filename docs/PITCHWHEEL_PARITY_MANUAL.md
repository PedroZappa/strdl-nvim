# Progressive inline pitchwheel parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol and result contract.
It is **not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never
open Neovim or run the wizard. Deterministic structure checks live in
`tests/helper/pitchwheel-parity.test.mjs`.

## 1. Purpose

`_pitchwheel()` draws note marks around a circle from captured pattern haps, so
it renders on a refresh-only evaluation. The wizard grants audio consent by
default, but its opening evaluation starts no set. The hidden page
paints the pinned `@strudel/draw` pitchwheel painter through
`runtime-helper/public/pitchwheel-options.mjs`. That helper forwards the
documented settings (`hapcircles`, `circle`, `edo`, `root`, `thickness`,
`hapRadius`, `mode`, `margin`), bounds numeric values and drops `id` because
captured per-widget haps carry no matching tag. The opt-in
`make real-engine-inline` check proves a real `_pitchwheel` PNG is emitted; this
walk proves the marks and options look right in a live terminal and survive
edits, scrolling and stress.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | no-widget negative case and one 200x200 wheel |
| T2 | single options | 8 | hapcircles, circle, edo, root, thickness, hapRadius, mode, margin |
| T3 | option combinations | 3 | boolean combo, all options, invalid fallbacks |
| T4 | multiple widgets | 3 | two wheels, mixed widget, repeated call |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | dense haps, two configured wheels, rapid eval, edit/scroll stress |

Total: **23 cases**. The deterministic test asserts tier order, increasing
steps and complexity, and that stress runs last. Do not skip ahead.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal; inside tmux,
   `set -g allow-passthrough on`.
2. Local helper dependencies and vendored Strudel assets. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Audio consent is granted by default and the opening evaluation is
   refresh-only; run `:StrdlEval` when a case needs a set. Visuals require
   `visual.enable = true` and a working image backend; otherwise record `skip`.
   The baseline case (`N002-baseline`) opts out of consent.

## 4. Procedure

```sh
make pitchwheel-parity
node scripts/pitchwheel-parity.mjs --list
node scripts/pitchwheel-parity.mjs --only N012-edo --run
node scripts/pitchwheel-parity.mjs --tier T2 --run
node scripts/pitchwheel-parity.mjs --resume --run
node scripts/pitchwheel-parity.mjs --no-launch --run
```

Each case opens an isolated Neovim through `scripts/visual-session.sh`, with a
temporary `.strudel` buffer carrying the case id, steps and check. The session
evaluates it once. In Neovim:

- `:StrdlEval` re-evaluates the buffer;
- `:StrdlVisual off` / `on` clears and restores inline frames;
- `:checkhealth strdl` confirms the backend and runtime;
- `:q` returns to the wizard to record a verdict.

Responses: `p` pass, `f` fail, `s` skip, `n` note, `r` relaunch, `q` quit.
Results are appended as JSONL under `tests/fixtures/pitchwheel-parity/results/`
(gitignored). A case passes only if one frame appears below each graphics line,
no frame leaks between lines or cases, the source buffer is unchanged, and
invalid options fall back without an error notice.

## 5. Boundaries

- `_pitchwheel` uses captured per-widget haps; the `id` tag filter is dropped.
- `mode` accepts only `flake` and `polygon`; other values use the upstream
  default. Numeric options are clamped to bounded ranges.
- The painter is upstream code from the pinned `@strudel/draw` bundle; this
  walk checks visible behaviour, not painter internals.
- A failure here should be reduced to a deterministic regression in
  `tests/helper/` or `tests/visual/` before being fixed.
