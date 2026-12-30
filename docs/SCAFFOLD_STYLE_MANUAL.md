# Scaffold style assessment (manual)

**Status:** Opt-in operator procedure for stylistic judgement of the generated
scaffold styles. It is **not** a gate: `tests/run.sh`, `make check`,
`make verify` and CI never open Neovim or play audio. Deterministic catalog
checks live in
[`tests/helper/scaffold-style-wizard.test.mjs`](../tests/helper/scaffold-style-wizard.test.mjs).
Human listening verdicts are recorded locally by the person running the walk.
Technical implementation checks live in
[`docs/SCAFFOLD_MANUAL.md`](SCAFFOLD_MANUAL.md) (`make scaffold-wizard`).

## 1. Purpose

`:StrdlScaffoldWizard` and `<leader>sW` offer seven bundled starting styles
(`minimal`, `house`, `techno`, `breakbeat`, `ambient`, `jazz`, `cinematic`) plus
separated instrument comments and per-section `stack(...)` expressions. This
walk asks whether those generated styles *sound* like their genres and whether
the code is pleasant to read and edit live. A pass means the musical character
is convincing; a fail means the style or readability needs work, even if the
implementation is technically correct.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | bundled feel | 7 | one listening judgement per starting style |
| T2 | readability | 2 | instrument comment separation and arrange section tracking |
| STRESS | contrast | 1 | back-to-back style switching without leftover artifacts |

Total: **10 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity. Do not skip
ahead: a weak basic feel makes contrast judgements hard to interpret.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+ and audio output available on this machine.
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. The controlled session grants audio consent by default, so playback cases
   need no extra command. It also sets `mapleader` to Space, so `<leader>sW`
   is pressed as `Space`, `s`, `W`. With `--no-launch`, grant consent with
   `:StrdlEnableAudio` in your own editor.

## 4. Procedure

```sh
make scaffold-style-wizard
make scaffold-style-wizard ARGS="--only ST006-jazz"
make scaffold-style-wizard ARGS="--tier T1"
make wizard WIZARD=scaffold-style-wizard ARGS="--resume"
node scripts/scaffold-style-wizard.mjs --list
node scripts/scaffold-style-wizard.mjs --only ST001-minimal --run
node scripts/scaffold-style-wizard.mjs --no-launch --run
```

Each case writes a temporary `.strudel` fixture containing the committed
generated style, numbered listening steps, the expected check and a repeatable
`--only` command. The wizard prints case details before launching Neovim and
again after it closes, because an alternate screen can erase the first print.

In the controlled session:

- `:StrdlEval buffer` plays the generated style fixture;
- `:StrdlHush` stops the current set;
- `:StrdlScaffoldWizard` or `<leader>sW` auditions another bundled style in a
  fresh buffer;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

At each case the wizard shows the response keys:

- `[p]ass` — the style or readability check passed as written.
- `[f]ail` — the style does not convincingly match its genre or is hard to read;
  a short reason is requested and stored.
- `[s]kip` — an environment limit, not a musical regression (no audio device,
  unsupported platform).
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

Do not record `pass` for a check you could not hear. Use `skip` with a reason.

## 6. Result contract

Each response is appended as one JSON line to
`tests/fixtures/scaffold-style-wizard/results/<timestamp>.jsonl`, or to the
path given by `--results`. Every line carries:

- `version`: `strdl/scaffold-style-wizard/1`
- `at`: ISO-8601 timestamp
- `case_id`, `title`, `tier`, `status`
- `note` when supplied

The log is the handoff back to the agent. The agent reads it, separates
environment `skip` s from real `fail` s, and tunes the bundled style presets or
generated layout accordingly.

## 7. Triage

- **A bundled style fails** — record which instrument, rhythm or harmony felt
  wrong and compare with `STYLE_PRESETS` in `lua/strdl/scaffold.lua` before
  changing the preset.
- **Readability fails** — record which instrument group or `stack(...)` line
  was hard to find; the fix belongs in `M.generate`.
- **Contrast fails** — record whether a previous set bled through (technical,
  file under `scaffold-wizard`) or whether two styles genuinely sound alike
  (stylistic, tune the presets).
- **Audio unavailable** — record `skip`; the deterministic gate and
  `real-scaffold` still verify evaluation without audio consent.
