# Scaffold setup wizard walk (manual)

**Status:** Opt-in operator procedure for `:StrdlScaffoldWizard`. It is **not**
a gate: `tests/run.sh`, `make check`, `make verify` and CI never open Neovim or
play audio. Deterministic catalog checks live in
[`tests/helper/scaffold-setup-wizard.test.mjs`](../tests/helper/scaffold-setup-wizard.test.mjs);
unit specs in `tests/unit/scaffold_spec.lua` cover the generator and prompt
flow. Human verdicts are recorded locally by the person running the walk.

## 1. Purpose

The setup wizard opens a fuzzy float directly (no "Press ENTER or type command
to continue" under `cmdheight = 0`), asks for an instrument-preset count with
repeatable preset picks assigned to successive sections, and in `custom` mode
asks for a section count and one name per section. Blank names keep the
positional preset name (with a repeat id starting at 1 on later cycles);
duplicate or reserved names re-prompt. This walk checks direct float entry,
preset assignment, early `Done`, blank-name defaults, validation, cancellation,
eight-section and five-preset stress, and repeated-run churn.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline setup | 3 | direct float entry, single and multiple presets |
| T2 | edge cases | 6 | early Done, repeat ids, name validation, cancel, bundled names |
| STRESS | stress and churn | 3 | eight sections, five presets, repeated runs, undo |

Total: **12 cases**. Complexity increases strictly across the catalog; do not
skip ahead: a single preset and four default sections must work before testing
counts, custom names or churn.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+ and a local Chromium discoverable by `scripts/chromium-env.sh`
   (or `CHROMIUM_PATH` set). Audio output is needed for the evaluation steps.
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. The controlled session grants audio consent by default; with `--no-launch`,
   grant consent with `:StrdlEnableAudio` before running commands.
4. Run the walk against the checkout that actually provides `strdl.scaffold`;
   an installed plugin copy does not include uncommitted wizard changes.

## 4. Procedure

```sh
make scaffold-setup-wizard
make scaffold-setup-wizard ARGS="--only SS001 --run"
make scaffold-setup-wizard ARGS="--only SS010-five-presets-eight-sections --run"
make scaffold-setup-wizard ARGS="--tier T2"
make scaffold-setup-wizard ARGS="--resume"
node scripts/scaffold-setup-wizard.mjs --list
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. Case details print before
Neovim opens and again after it closes, because an alternate screen can erase
the first print.

In the controlled session:

- `:StrdlScaffoldWizard` or `<leader>sW` opens the fuzzy float (`<CR>`
  confirms, `<Esc>` cancels);
- `How many instrument presets?` (1-5) is followed by that many
  `Instrument preset (n/N)` prompts, with `Done` offered after the first pick;
- in both styles, `How many sections?` (1-8) is followed by one name prompt
  per section; clearing the input keeps the prefilled positional name, and
  duplicate or reserved names re-prompt with a warning;
- `:StrdlEval buffer` evaluates, `:StrdlHush` stops the set, `u` undoes one
  insert and `:q` returns to the wizard so you can record a verdict.

Record an environment `[s]kip` if the local machine cannot sustain eight
sections or consecutive evaluations; do not record a skip for a hit-enter
prompt, a wrong voice assignment or a validation failure.

## 5. Response protocol

- `[p]ass` — the check passed as written.
- `[f]ail` — hit-enter prompt, lost or wrong preset voice, skipped name prompt,
  invalid name accepted, stale float or evaluation error; a short reason is
  requested.
- `[s]kip` — an environment limit such as missing audio output or machine load.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response appends one JSON line to
`tests/fixtures/scaffold-setup-wizard/results/<timestamp>.jsonl` (or
`--results`) carrying `version` (`strdl/scaffold-setup-wizard/1`), ISO-8601
`at`, `case_id`, `title`, `tier`, `status`, and optional `note`. `--resume`
aggregates every timestamped log: a later `fail` or `skip` overrides an earlier
`pass`, and a `note` leaves the verdict unchanged.

## 7. Triage

- **"Press ENTER or type command to continue" appears:** check that no
  `messages clear` / blank `echo` runs before the picker and that the active
  checkout provides the updated `strdl.scaffold`.
- **A preset voice lands on the wrong section:** check the pick order and the
  positional mapping (preset `i` supplies section `i`, cycling); layer voices
  merge in order so later presets override earlier ones.
- **Blank section name produced a different name:** check the prefilled default
  for that position (`intro`, `verse`, `chorus`, `outro`, then `intro1`,
  `verse1`, …); empty input keeps that exact default.
- **Duplicate or reserved name was accepted:** check `M.validate` and the
  wizard's re-prompt warning; report the exact typed name.
- **Stale float after cancel or repeated runs:** check the picker augroup and
  buffer cleanup and whether any message command fired between floats.
