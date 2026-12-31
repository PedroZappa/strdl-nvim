# Effect chains walk (manual)

**Status:** Opt-in operator procedure for `:StrdlEffect` and `<leader>sp`. It
is **not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never
open Neovim or play audio. Deterministic catalog checks live in
[`tests/helper/effects-wizard.test.mjs`](../tests/helper/effects-wizard.test.mjs),
and the opt-in real-engine check `make real-effects` verifies every chain.
Human verdicts are recorded locally by the person running the walk.

## 1. Purpose

`:StrdlEffect [chain] [static|sliders]` applies a vetted effect chain to the
instrument under the cursor without evaluating or starting a set. This walk
covers the human-visible boundary: picker ergonomics, active-effect tags, live
slider bars, hand-edit resilience, resolution from scaffold constants and
arbitrary patterns, and audible results after evaluation.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | apply and toggle | 5 | static apply, comment-off, toggle/undo, clear, stack lead, dimmed comment tag |
| T2 | picker and sliders | 7 | `<Tab>` formatted preview, keyboard/mouse slider drag, named shared bars, hand-edit toggle, generic toggle, default slider variant |
| T3 | resolution | 4 | layer `*Notes` consts, arbitrary patterns, commented-line reapply, active-line toggle |
| STRESS | swap and play | 1 | swapping one slot then evaluating the whole set |

Total: **17 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity. Do not skip
ahead: slider behavior is easier to judge once static apply is solid.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+, audio output available, and a local Chromium discoverable by
   `scripts/chromium-env.sh` (or `CHROMIUM_PATH` set).
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. The controlled session grants audio consent by default; `:StrdlEval buffer`
   starts a set. With `--no-launch`, grant consent with `:StrdlEnableAudio`.

## 4. Procedure

```sh
make effects-wizard
make effects-wizard ARGS="--only FX010-picker-tab"
make effects-wizard ARGS="--tier T2"
make effects-wizard ARGS="--resume"
node scripts/effects-wizard.mjs --list
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. Case details print before
Neovim opens and again after it closes, because an alternate screen can erase
the first print.

In the controlled session:

- `:StrdlEffect [chain] [static|sliders]` or `<leader>sp` applies an effect
  (`sliders` is the default, ADR-0099);
- `<Tab>` in the picker toggles static/slider variants with a live formatted
  preview (target, one chained call per line, slider value/range/step table);
- `<Left>`/`<Right>` (or `<C-Left>`/`<C-Right>`) on a slider line adjusts the
  parameter live without re-evaluation; left-mouse dragging is enabled by
  default and aligned with the rendered `●` dot, and shared lines prefix each
  bar with its effect method;
- `:StrdlEval buffer`, `:StrdlHush` and `u` evaluate, stop and undo;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

- `[p]ass` — the check passed as written.
- `[f]ail` — the chain landed on the wrong line, a tag/slider was missing, or
  the sound did not behave as expected; a short reason is requested.
- `[s]kip` — an environment limit such as missing audio output.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response appends one JSON line to
`tests/fixtures/effects-wizard/results/<timestamp>.jsonl` (or `--results`)
carrying `version` (`strdl/effects-wizard/1`), ISO-8601 `at`, `case_id`,
`title`, `tier`, `status`, and optional `note`.

## 7. Triage

- **Wrong line edited** — record the cursor position and the line changed;
  resolution logic lives in `lua/strdl/effects_apply.lua`.
- **Tag or slider missing** — check `refresh_tags` / `set_tag` and the
  `strdl.slider` refresh on `TextChanged`; the chain must contain `slider(...)`
  for slider variants. A commented effect line keeps its tag with the dimmed
  `StrdlEffectInactive` background (ADR-0092).
- **Toggle after hand edit fails** — check the content-keyed slot map in
  `effects_apply.lua`.
- **Strudel control fails** — record the chain name and variant;
  `make real-effects` checks all registered chains in the pinned engine.
- **Audio unavailable** — record `skip`; deterministic specs and
  `make real-effects` still verify the implementation.
