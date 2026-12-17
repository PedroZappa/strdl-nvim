# Progressive piano-roll parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; the visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol, and result contract.
It is **not** a required gate: `tests/run.sh`, `make check`, `make verify`, and
CI never open Neovim or run the wizard. The deterministic structure checks live
in `tests/helper/pianoroll-parity.test.mjs`.

## 1. Purpose

The opt-in `make real-pianoroll-matrix` proves that 41 settings produce real
canvas PNGs. It cannot prove that the frames are correct in a live terminal,
that several widgets keep their own anchors, or that editing and stress do not
leave stale images. This walk closes that human-visible boundary one step at a
time: each tier adds complexity, and the last tier is deliberately stress.

What is being checked is the inline `_pianoroll()` widget and its parity with
the pinned Strudel REPL painter, including the wrapper options that
`runtime-helper/public/pianoroll-window.mjs` now applies (`cycles`, `playhead`,
`overscan`, `hideNegative`) and the painter options forwarded from source.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | one frame, correct anchor, and a no-widget negative case |
| T2 | single options | 9 | one wrapper or painter option at a time |
| T3 | option combinations | 4 | interacting settings on one call, including the documented key set and deprecated `timeframe` |
| T4 | multiple widgets | 5 | per-line capture, repeated calls, declarations, transformations |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | many notes, seven widgets, rapid eval, option overload and edits |

Total: **27 cases**. The deterministic test asserts that tier order is
`T1 → T2 → T3 → T4 → T5 → STRESS`, that steps increase inside each tier, that
the complexity annotation increases strictly across the whole walk, and that
every stress case is more complex than every earlier case. Do not skip ahead:
a failure in an early tier makes later results hard to interpret.

Each case's printed steps are also embedded as comments in the temporary
`.strudel` buffer, so the instructions survive Neovim's alternate screen.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.13+ with `vim.ui.img` support and a Kitty-protocol terminal.
   Inside tmux, `set -g allow-passthrough on` is required.
2. Local helper dependencies and vendored Strudel assets. If missing, run
   `make install-runtime` — this modifies the checkout and may use the
   network, so run it only with explicit approval.
3. A local Chromium executable discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Audio consent is granted by default, but the opening evaluation is
   refresh-only. All cases use the refresh-only visual path and no `gain()`
   modifier; gain lowers the painter's `globalAlpha`, which made notes nearly
   invisible. Run `:StrdlEval` only when a case needs a set; the baseline case
   (`P002-baseline`) opts out of consent.

Confirm the setup with `:checkhealth strdl`. A missing backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression.

## 4. Procedure

From the repository root:

```sh
make pianoroll-parity            # node scripts/pianoroll-parity.mjs --run
```

The wizard prints the current tier, case id, title, and every check step before
Neovim opens, then repeats them after it closes. `scripts/visual-session.sh`
opens an isolated Neovim session, enables `vim.ui.img`, starts the hidden
runtime, and evaluates the temporary buffer once. In Neovim:

1. Wait for the "hidden runtime ready" notice and inspect the inline frames.
2. Follow the numbered steps printed for the case. Some cases ask you to edit
   the pattern or run `:StrdlVisual off` / `on` and `:StrdlEval` again.
3. Return with `:q`. The wizard then asks for a verdict.

Useful flags:

```sh
node scripts/pianoroll-parity.mjs --list                 # list cases by tier
node scripts/pianoroll-parity.mjs --only P013 --run      # one case by id substring
node scripts/pianoroll-parity.mjs --tier T4 --run        # one tier
node scripts/pianoroll-parity.mjs --stress --run         # stress tier only
node scripts/pianoroll-parity.mjs --resume --run         # skip cases already passed
node scripts/pianoroll-parity.mjs --no-launch --run      # record verdicts without Neovim
node scripts/pianoroll-parity.mjs --results /tmp/x.jsonl --run
```

`--only`, `--tier` and `--stress` are for focused follow-ups. A first full run
should walk every tier in order. `--resume` reads the latest local log, or the
file given by `--results`.

## 5. Response protocol

| Key | Meaning |
| --- | --- |
| `p` | pass — every expected image appeared and the check criterion holds |
| `f` | fail — a frame was missing, stale, misplaced, duplicated, or errored |
| `s` | skip — environment blocked the check; a reason is recorded |
| `n` | note — attach free text without setting a status, then answer again |
| `r` | relaunch — reopen the current case without recording a verdict or moving on |
| `q` | quit — stop early; already-recorded verdicts are kept |

Responses are appended as JSON lines to a timestamped file under
`tests/fixtures/pianoroll-parity/results/` (gitignored). Each record carries
`version = 'strdl/pianoroll-parity/1'`, `at`, `case_id`, `title`, `tier`,
`status`, and an optional `note` for non-pass results. The wizard prints a
pass/fail/skip/note summary and the log path when it ends.

## 6. What each tier proves

- **T1** — a graphics call is required for a frame; a single piano-roll is
  placed below its own line with the expected notes and centered playhead.
- **T2** — each option changes the frame in the way its name implies. In
  particular `cycles` /`playhead`/`overscan` change the query window and
  `hideNegative` drops pre-cycle-zero haps in a fresh session.
- **T3** — options compose; the all-keys call (including deprecated `timeframe`)
  renders without a parser or
  evaluation error.
- **T4** — per-widget patterns win over the stacked buffer; repeated calls get
  their own anchors; declarations do not create widgets; `.color()` after
  `_punchcard` is reflected but after `_pianoroll` is not.
- **T5** — editing updates the existing image in place, the visual gate clears
  and restores frames, and scrolling keeps the frame below its source line.
- **STRESS** — a tall canvas still shows every note, seven mixed widgets stay
  independent, rapid evaluation leaves one frame, and quoted values with many
  keys survive repeated edits.

Known boundaries that are **not** failures: `id` is a no-op because each
widget has its own captured pattern; `smear` does not accumulate traces across
frames because each frame uses a fresh offscreen canvas; scope/spectrum
baseline frames without an audio grant; no text fallback and no Hydra surface.

## 7. Failure triage

| Symptom | Likely cause |
| --- | --- |
| one tier fails, earlier tiers passed | the option or interaction introduced in that tier |
| `_pianoroll` frame missing but other widgets render | widget detection or per-line pattern capture |
| two frames on the same row | source-range anchoring from `StrdlEvalPre` / `source_map.lua` |
| old notes survive an edit | frame reuse / transmit cache invalidation |
| frame covers the source line | reserved virtual rows / tmux title-row offset |
| every case shows a notice | image backend or terminal setup, not the painter |
| stress-only duplicates or ghosts | latest-wins evaluation or per-occurrence image ids |

A human failure should be reduced to a deterministic regression test in
`tests/visual/`, `tests/helper/`, or `tests/integration/` before being fixed.

## 8. Relationship to other checks

- `NO_COLOR=1 make verify` gates the catalog, filtering, buffering, and wizard
  wiring without a browser or terminal.
- `make real-pianoroll-matrix` checks 41 real canvas PNG hashes, including the
  `hide-negative` case that proves the wrapper filter is applied.
- `make real-engine-inline` checks per-line widget keys and baseline analyser
  frames in the real hidden engine.
- `make visual-matrix` covers every combination of 1–5 graphics calls.
- This walk is the human, escalating complement to all of the above. It never
  installs dependencies, contacts a network service, or sends telemetry; only
  the explicitly invoked `make install-runtime` has network side effects.
