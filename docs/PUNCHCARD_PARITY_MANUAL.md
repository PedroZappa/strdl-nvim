# Progressive punchcard parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; the visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol, and result contract.
It is **not** a required gate: `tests/run.sh`, `make check`, `make verify`, and
CI never open Neovim or run the wizard. The deterministic structure checks live
in `tests/helper/punchcard-parity.test.mjs`.

## 1. Purpose

The opt-in `make real-punchcard-matrix` proves that 28 settings produce real
canvas PNGs with forwarded option changes and deliberate no-ops. It cannot
prove that the frames are correct in a live terminal, that several widgets keep
their own anchors, or that editing and stress do not leave stale images. This
walk closes that human-visible boundary one step at a time: each tier adds
complexity, and the last tier is deliberately stress.

The hidden page applies `runtime-helper/public/punchcard-options.mjs` before
creating the raw painter. It drops `id` because captured haps carry no REPL tag;
forwarding it would filter out every note. `cycles` and `playhead` remain in the
options but are overridden by the pinned painter's fixed `[-2, 2]` timeframe,
so they are documented no-ops rather than silently rewritten. All other
settings are passed to `getPunchcardPainter` unchanged. No audio consent is
needed; cases are refresh-only and carry no `gain()` modifier, which would
otherwise lower the painter's alpha and hide the notes.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | one frame, correct anchor, and a no-widget negative case |
| T2 | single options | 12 | fold, vertical, labels, flips, colours, fill/stroke, negative haps, smear, tag/window no-ops |
| T3 | option combinations | 3 | style, MIDI range, filtering with flips and labels |
| T4 | multiple widgets | 3 | two punchcards, mixed widgets, post-call transformations |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | many notes, seven widgets, rapid eval, option overload |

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
   refresh-only. All cases use the refresh-only visual path; run `:StrdlEval`
   only when a case needs a set. The baseline case (`C002-baseline`) opts out of
   consent.

Confirm the setup with `:checkhealth strdl`. A missing backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression.

## 4. Procedure

From the repository root:

```sh
make punchcard-parity          # node scripts/punchcard-parity.mjs --run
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
node scripts/punchcard-parity.mjs --list                 # list cases by tier
node scripts/punchcard-parity.mjs --tier T2 --run         # one tier only
node scripts/punchcard-parity.mjs --stress --run          # stress tier only
node scripts/punchcard-parity.mjs --only id-noop --run    # one case
node scripts/punchcard-parity.mjs --resume --run          # skip previously passed cases
node scripts/punchcard-parity.mjs --no-launch --run       # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, and
`[q]uit`. A note can be attached to any case; a failed case asks for a short
reason. Relaunching reopens the current case without recording a verdict or
moving on; with `--no-launch` it repeats the case details. Quitting early keeps
the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/punchcard-parity/results/` (gitignored). Every record carries
`version: "strdl/punchcard-parity/1"`, an ISO timestamp, `case_id`, `status`,
and optional `note` / `title` / `tier` fields. Use `--results <path>` to write
to a specific file and `--resume` to continue from the latest log. The
deterministic test only checks that the result-log helpers are exported; it
never reads a human verdict as a pass condition.

## 6. Triage

- **No image at all:** check the backend notice and `:checkhealth strdl`;
  record `skip` for an environment issue, `fail` for a missing frame with a
  healthy backend.
- **Blank frame with `id` set:** the tag filter regressed; the hidden page must
  drop `id` before calling `getPunchcardPainter`.
- **Cycles/playhead appear to change the window:** the fixed timeframe was
  accidentally rewritten; note the case id and both frames.
- **Settings ignored:** capture the HTML contract failure from
  `tests/helper/engine.test.mjs` and the case id.
- **Stale frame after edit or toggle:** lifecycle cleanup regressed; note how
  many frames remained and on which source row.

## 7. Relationship to other checks

- `make test` / `make check` / `make verify`: deterministic Lua and Node helper
  specs only. They cover pure option handling, the hidden-page contract, and
  the operator catalog structure.
- `make real-punchcard-matrix`: opt-in hidden Chromium run that validates 28
  frames, distinct widget keys, option-driven PNG differences, and deliberate
  no-op cases without audio.
- `make pianoroll-parity` / `make scope-parity`: the same walk for the other two
  widgets with completed parity work.
- `make visual-matrix`: broad 7-widget coverage, including punchcard; this walk
  is the deeper punchcard-specific follow-up.
