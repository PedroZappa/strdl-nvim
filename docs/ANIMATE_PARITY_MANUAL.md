# Progressive inline animate parity walk (manual)

**Status:** deferred for v1.0.0. The catalog and wizard remain committed, but
upstream `Pattern.animate` is still under development, so no human verdicts
should be collected from this walk until it is fully implemented and testable.
See [`ROADMAP.md`](ROADMAP.md) R-91. This was an opt-in, human-executed
procedure;
visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol and result contract.
It is **not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never
open Neovim or run the wizard. Deterministic structure checks live in
`tests/helper/animate-parity.test.mjs`.

## 1. Purpose

`_animate()` is a plugin-specific marker: upstream `Pattern.animate` owns a
full-screen canvas and rAF loop, so the hidden page captures one frame on an
offscreen 500x60 canvas and drives it from the helper frame clock. The marker is
stripped before Strudel evaluates the code, and only `smear` is forwarded.
`runtime-helper/public/animate-options.mjs` parses and clamps it to `[0, 1]`
with a default of `0.5`. The opt-in `make real-engine-inline` check proves a
real PNG is emitted; this walk proves trails, marker stripping and lifecycle
behaviour in a live terminal.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | no-widget negative case and one animate frame |
| T2 | single options | 8 | smear 0, 0.5, 1, negative, oversized, invalid, bare and formatted calls |
| T3 | option combinations | 3 | mixed widget, trailing transform, dense pattern |
| T4 | multiple widgets | 3 | two markers, mixed widgets, bare marker |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | dense events, five widgets, rapid eval, smear extremes with edits |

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
   refresh-only. Run `:StrdlEval` to start a set for smear cases that need
   moving
   shapes; no grant command is needed.

## 4. Procedure

```sh
make animate-parity
node scripts/animate-parity.mjs --list
node scripts/animate-parity.mjs --only A011-smear-half --run
node scripts/animate-parity.mjs --tier T2 --run
node scripts/animate-parity.mjs --resume --run
node scripts/animate-parity.mjs --no-launch --run
```

Each case opens an isolated Neovim through `scripts/visual-session.sh`, with a
temporary `.strudel` buffer carrying the case id, steps and check. The session
evaluates it once. In Neovim:

- `:StrdlEval` re-evaluates the buffer and reinstalls the hidden canvas;
- `:StrdlEval` starts a set; audio consent is already granted in the session;
- `:StrdlVisual off` / `on` clears and restores inline frames;
- `:checkhealth strdl` confirms the backend and runtime;
- `:q` returns to the wizard to record a verdict.

Responses: `p` pass, `f` fail, `s` skip, `n` note, `r` relaunch, `q` quit.
Results are appended as JSONL under `tests/fixtures/animate-parity/results/`
(gitignored). A case passes only if one 500x60 frame appears at the right row,
the trail matches the documented smear, no plugin-only marker reaches Strudel,
and no stale canvas or rAF loop survives re-evaluation.

## 5. Boundaries

- Multiple `_animate` calls share one hidden canvas and one `_animate:0` frame;
  this is an upstream constraint, not a missing widget. A030 documents it.
- Only `smear` is forwarded; other object keys are ignored by the marker.
- Each frame uses a fresh offscreen canvas, so `smear` fades within a frame but
  does not accumulate across separate evaluations.
- Pixel parity with the web REPL is incomplete (ADR-0038); this walk checks
  visible behaviour, not byte-identical frames.
- A failure here should be reduced to a deterministic regression in
  `tests/helper/` or `tests/visual/` before being fixed.
