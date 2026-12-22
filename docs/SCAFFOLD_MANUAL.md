# Song-structure scaffold walk (manual)

**Status:** Opt-in operator procedure for R-103. It is **not** a gate:
`tests/run.sh`, `make check`, `make verify` and CI never open Neovim or run this
wizard. Deterministic catalog checks live in
[`tests/helper/scaffold-wizard.test.mjs`](../tests/helper/scaffold-wizard.test.mjs).
This document owns the tier definition, prerequisites, response protocol,
result contract and triage. Human verdicts are recorded locally by the person
running the walk.

## 1. Purpose

`:StrdlScaffold` and `<leader>sC` insert a fixed `intro` / `verse` / `chorus` /
`outro` template plus one `arrange` timeline. The deterministic gate already
proves insertion, undo, refusal, zero evaluation and the command/keymap
surface. This walk covers the boundary a fake cannot: real buffer ergonomics
and actual whole-buffer playback order at the pinned Strudel packages. The
opt-in `make real-scaffold` check proves the template evaluates without an
error; this walk proves the human-visible behavior.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | buffer edits | 4 | insert, one-step undo, non-Strudel refusal, keymap |
| T2 | runtime playback | 2 | section eval, whole-buffer `arrange` with `hush` |
| STRESS | stress | 1 | hand edits and repeated re-evaluation |

Total: **7 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity. Do not skip
ahead: an early failure makes later playback results hard to interpret.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+; no terminal image support is required for this walk.
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. The controlled session grants audio consent by default, so the playback
   cases need no extra command. It also sets `mapleader` to Space, so
   `<leader>sC` is pressed as `Space`, `s`, `C`. If you run `--no-launch` in
   your own editor, grant consent with `:StrdlEnableAudio` before
   `S011-arrange` and use your own leader key.

## 4. Procedure

```sh
make scaffold-wizard
node scripts/scaffold-wizard.mjs --list
node scripts/scaffold-wizard.mjs --only S002-undo --run
node scripts/scaffold-wizard.mjs --tier T2 --run
node scripts/scaffold-wizard.mjs --resume --run
node scripts/scaffold-wizard.mjs --no-launch --run
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. The wizard prints case
details before launching Neovim and again after it closes, because an
alternate screen can erase the first print. With `--no-launch`, no editor is
opened: use the printed steps in your own session and record the verdict.

In the controlled session:

- `:StrdlScaffold` or `<leader>sC` (Space, s, C in the controlled session)
  inserts the template at the cursor;
- `:StrdlEval node` evaluates the section under the cursor;
- `:StrdlEval buffer` evaluates the whole `arrange` timeline;
- `:StrdlHush` stops the current set;
- `:checkhealth strdl` inspects runtime, consent and helper state;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

At each case the wizard shows the response keys:

- `[p]ass` — the check passed as written.
- `[f]ail` — the check failed; a short reason is requested and stored.
- `[s]kip` — an environment limit, not a regression (no browser, no audio
  device, unsupported platform).
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

Do not record `pass` for a check you could not run. Use `skip` with a reason.

## 6. Result contract

Each response is appended as one JSON line to
`tests/fixtures/scaffold-wizard/results/<timestamp>.jsonl`, or to the path
given by `--results`. Every line carries:

- `version`: `strdl/scaffold-wizard/1`
- `at`: ISO-8601 timestamp
- `case_id`, `title`, `tier`, `status`
- `note` when supplied

The log is the handoff back to the agent. The agent reads it, separates
environment `skip` s from real `fail` s, and decides whether R-103's operator
exit criteria are met. A failure or an unexplained skip keeps the item open.

## 7. Triage

- **Insert or undo fails** — stop; higher tiers are not meaningful.
- **Refusal fails** — check `filetype` handling in `strdl.scaffold.apply`.
- **Section eval fails** — check eval scope and top-level declaration
  composition; do not proceed to whole-buffer playback.
- **Arrange playback fails** — record exactly which section and cycle count
  was wrong; compare with `arrange` in `runtime-helper/public/vendor` before
  blaming the plugin.
- **Audio unavailable** — record `skip`; the deterministic and real-engine
  checks still cover evaluation without consent.
- **No Kitty/image support** — irrelevant to this walk; audio and buffer edits
  work without inline visuals.
