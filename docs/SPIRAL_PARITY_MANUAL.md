# Progressive inline spiral parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; the visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol, and result contract.
It is **not** a required gate: `tests/run.sh`, `make check`, `make verify`, and
CI never open Neovim or run the wizard. The deterministic structure checks live
in `tests/helper/spiral-parity.test.mjs`.

## 1. Purpose

`_spiral()` is driven by pattern haps, so unlike the analyser widgets it renders
on a refresh-only evaluation. The wizard grants audio consent by default, but
its opening evaluation starts no set; run `:StrdlEval` when a case needs live
rotation, such as S013. The opt-in `make real-spiral-matrix` proves
that each documented setting produces a real canvas PNG with a distinct widget
key and option-driven pixel changes. It cannot prove that the arms and playhead
look right in a live terminal, that edits and stress leave no stale images, or
that rotation behaves as documented. This walk closes that human-visible
boundary one step at a time.

The hidden page paints the pinned `@strudel/draw` spiral painter through
`runtime-helper/public/spiral-options.mjs`. That helper mirrors the `Ye` / `me`
spiral painter (`@strudel/draw@1.2.6`) and the REPL wrapper: `size` becomes the
canvas dimension (275 by default) and the painter
receives `size / 5`; the documented numeric, colour and cap options are bounded
and forwarded, and invalid values fall back to upstream defaults. The REPL's
`id` tag filter is deliberately dropped because the captured haps are already
isolated per widget. See [`USER_MANUAL.md`](USER_MANUAL.md) for the documented
option contract.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | no-widget negative case and one spiral frame |
| T2 | single options | 8 | size, inset, stretch, steady, fade, cap, thickness, colours |
| T3 | option combinations | 3 | geometry/style combo, playhead combo, invalid fallbacks |
| T4 | multiple widgets | 3 | two spirals, explicit id, mixed widget |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | dense haps, seven widgets, rapid eval, option overload |

Total: **23 cases**. The deterministic test asserts that tier order is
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
4. **Audio consent is granted by default** in every wizard session. The opening
   evaluation is refresh-only, so run `:StrdlEval` to start a set; S013 needs a
   running set to observe rotation over time. Stop it before moving on. The T1
   baseline case (`S002-baseline`) opts out of consent.

Confirm the setup with `:checkhealth strdl`. A missing backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression. A missing
frame with a healthy backend is a real failure.

## 4. Procedure

From the repository root:

```sh
make spiral-parity            # node scripts/spiral-parity.mjs --run
```

The wizard prints the current tier, case id, title, and every check step before
Neovim opens, then repeats them after it closes. `scripts/visual-session.sh`
opens an isolated Neovim session, enables `vim.ui.img`, starts the hidden
runtime, and evaluates the temporary buffer once. In Neovim:

1. Wait for the "hidden runtime ready" notice and inspect the inline frames.
2. Follow the numbered steps printed for the case. Some cases ask you to edit
   the pattern, start a set, or run `:StrdlVisual off` / `on` and `:StrdlEval`
   again.
3. Return with `:q`. The wizard then asks for a verdict.

Useful flags:

```sh
node scripts/spiral-parity.mjs --list                    # list cases by tier
node scripts/spiral-parity.mjs --tier T2 --run            # one tier only
node scripts/spiral-parity.mjs --stress --run             # stress tier only
node scripts/spiral-parity.mjs --only size --run          # one case
node scripts/spiral-parity.mjs --resume --run             # skip previously passed cases
node scripts/spiral-parity.mjs --no-launch --run          # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, and `[q]uit`. A note can
be attached to any case; a failed case asks for a short reason. Quitting early
keeps the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/spiral-parity/results/` (gitignored). Every record carries
`version: "strdl/spiral-parity/1"`, an ISO timestamp, `case_id`, `status`, and
optional `note` / `title` / `tier` fields. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test only checks that the result-log helpers are exported; it never reads a
human verdict as a pass condition.

## 6. Triage

- **No image at all:** check the backend notice and `:checkhealth strdl`;
  record `skip` for an environment issue, `fail` for a missing frame with a
  healthy backend.
- **Frame is blank or shows only the playhead:** the haps were filtered out.
  The REPL `id` tag must not reach the painter; capture the rewritten source and
  the case id.
- **Frame is always 275×275 despite `size` :** the wrapper-derived canvas size
  was lost; check that `spiralCanvasSize` is used for `emitCanvasFrame`.
- **Options ignored:** the hidden page must call `.spiral(spiralOptions(...))`
  and paint with the last appended painter; capture the HTML contract failure
  from `tests/helper/engine.test.mjs` and the case id.
- **Two lines show the same spiral:** per-widget capture regressed; attach both
  frames to the result note.
- **Arms do not rotate with `steady` :** confirm a set is running for S013; the
  rotation comes from the live clock, not a refresh-only snapshot.
- **Stale frame after edit or toggle:** lifecycle cleanup regressed; note how
  many frames remained and on which source row.

## 7. Relationship to other checks

- `make test` / `make check` / `make verify`: deterministic Lua and Node helper
  specs only. They cover pure spiral option bounds and geometry, the operator
  catalog structure, and hidden-page contract strings.
- `make real-spiral-matrix`: opt-in hidden Chromium run that validates the
  documented settings and distinct widget keys without audio.
- `make visual-matrix`: broad 7-widget coverage, including a baseline spiral;
  this walk is the deeper spiral-specific follow-up.
- `make real-engine-inline`: includes the no-consent spiral frame assertion
  for per-line widget capture.
