# Mixer sliders toggle walk (manual)

**Status:** Opt-in operator procedure for `:StrdlMixer <preset> toggle`. It is
**not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never open
Neovim or play audio. Deterministic catalog checks live in
[`tests/helper/mixer-variant-wizard.test.mjs`](../tests/helper/mixer-variant-wizard.test.mjs),
and `make real-mixer` verifies bus shapes in the pinned headless engine. Human
verdicts are recorded locally by the person running the walk.

## 1. Purpose

ADR-0102 added `:StrdlMixer <preset> toggle` to switch one mixer preset between
`sliders` and `static` while keeping the last tuned value in the parent method
(or the live slider value on toggle). Every successful `:StrdlMixer` command
rewrites the buffer and evaluates it; the `strdl.mixer` core API remains a pure
edit. Bare `:StrdlMixer toggle` keeps its remove/restore memory contract. This
walk checks the baseline toggle, tuned-value carry in both directions, shared
evaluation, edge cases (preset memory, invalid arguments, added buses, undo)
and stress (sixteen buses, rapid churn, line insertions and UTF-16 offsets).

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline toggle | 4 | variant flip, tuned-value carry, evaluation |
| T2 | edge cases | 6 | bare toggle, memory, invalid args, buses, undo |
| STRESS | stress and churn | 3 | sixteen buses, rapid toggles, UTF-16 shifts |

Total: **13 cases**. Complexity increases strictly across the catalog; do not
skip ahead: value carry must hold on a single preset before testing swaps or
churn.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+, audio output available, and a local Chromium discoverable by
   `scripts/chromium-env.sh` (or `CHROMIUM_PATH` set).
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. The controlled session grants audio consent by default; `:StrdlMixer`
   evaluates the buffer through the normal runtime path. With `--no-launch`,
   grant consent with `:StrdlEnableAudio` before running commands.

## 4. Procedure

```sh
make mixer-variant-wizard
make mixer-variant-wizard ARGS="--only MV001 --run"
make mixer-variant-wizard ARGS="--only MV011-sixteen-bus-toggle --run"
make mixer-variant-wizard ARGS="--tier T2"
make mixer-variant-wizard ARGS="--resume"
node scripts/mixer-variant-wizard.mjs --list
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. Case details print before
Neovim opens and again after it closes, because an alternate screen can erase
the first print.

In the controlled session:

- `:StrdlMixer <preset> toggle` switches sliders/static, keeps tuned values in
  the parent methods, rewrites the block and evaluates the whole buffer;
- `:StrdlMixer toggle` removes or restores the remembered mixer block and
  evaluates the buffer;
- `:StrdlMixerBus [effect]` adds a vetted effect bus wired to every track;
- `<Left>`/`<Right>` (or mouse drag) tunes slider values live;
- `:StrdlMixer studio static` / `:StrdlMixer studio sliders` set an explicit
  variant;
- `:StrdlHush`, `u` and `:q` stop the set, undo and return to the wizard so you
  can record a verdict.

For stress cases, record an environment `[s]kip` if the local machine cannot
sustain sixteen buses or eight consecutive evaluations; do not record a skip
for a wrong value, a duplicated block or an evaluation error.

## 5. Response protocol

- `[p]ass` — the check passed as written.
- `[f]ail` — lost tuned value, wrong parent literal, duplicate block, stale
  evaluation or error; a short reason is requested.
- `[s]kip` — an environment limit such as missing audio output or machine load.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response appends one JSON line to
`tests/fixtures/mixer-variant-wizard/results/<timestamp>.jsonl` (or `--results`)
carrying `version` (`strdl/mixer-variant-wizard/1`), ISO-8601 `at`, `case_id`,
`title`, `tier`, `status`, and optional `note`. `--resume` aggregates every
timestamped log: a later `fail` or `skip` overrides an earlier `pass`, and a
`note` leaves the verdict unchanged.

## 7. Triage

- **Static literal lost the tuned value:** check that the slider was tuned
  before the first toggle and that `:StrdlMixer <preset> toggle` was used;
  compare the parent method's argument with the live bar value.
- **Slider returned to its default:** check whether the static literal was
  hand-edited after the previous toggle and whether the tuned value survived
  `:StrdlMixer off` / bare toggle memory.
- **No audible change after the command:** check the runtime session is ready
  and audio consent was granted; a refused command (invalid variant) must not
  re-evaluate.
- **Missing bars after sixteen buses or line shifts:** check `MAX_SLIDERS`
  coverage and persistent stable slider ids; report a regression with the case
  id and the first slider whose bar disappears.
