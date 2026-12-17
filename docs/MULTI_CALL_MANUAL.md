# Progressive multi-call-per-line visual walk (manual)

**Status:** opt-in, human-executed procedure. The catalog is committed; the
verdicts are recorded locally by the person running them. This document owns
the tier definition, response protocol, and result contract. It is **not** a
gate: `tests/run.sh`, `make check`, `make verify`, and CI never open Neovim or
run the wizard. Deterministic structure checks live in
`tests/helper/multi-call-wizard.test.mjs`.

## 1. Purpose

`make visual-matrix` now covers the v1.0.0 widget space with one graphics call
per source line and reaches 66 passing verdicts. It deliberately does not grow
to cover several calls on the same line: that would multiply the case count and
mix two different boundaries in one walk. This wizard owns the denser cases.

A real hidden-engine probe confirmed that chained, nested and stacked calls on
one source line each produce a distinct `widget_key` such as `_pianoroll:0` and
`_punchcard:0`. The editor renders each later call on its own display-only
virtual line, with Strudel syntax highlighting from the capture query (or a
token-scan fallback), and places that call's frame below it; the source buffer
is never edited. What a deterministic probe cannot prove is what the operator
sees:
whether both frames appear at all, whether the virtual line break and frame
stay visually distinct, whether they overlap the next source line, and whether
edits or scrolling move every frame with the row. This walk checks that boundary
one step at a time.

Each case prints its expected frame count and helper keys, so a verdict is
checked against a concrete expectation instead of "looks fine".

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | same widget twice | 2 | two piano rolls or two punchcards on one line |
| T2 | mixed widgets | 4 | painter pairs, analyser pairs, differing frame sizes |
| T3 | three calls and options | 4 | three chained kinds, per-call options, `.color()`, nested `.add()` |
| T4 | stack and variables | 3 | two-call stack, three-call multi-line stack, variable-backed calls |
| T5 | edit and lifecycle | 4 | edit one call, scroll, insert a line, visual toggle |
| STRESS | stress | 4 | four kinds, five kinds, four identical calls, two dense rows |

Total: **21 cases**. The deterministic test asserts that tier order is
`T1 → T2 → T3 → T4 → T5 → STRESS`, that steps increase inside each tier, that
complexity increases strictly across the whole walk, and that every stress case
is more complex than every earlier case. Do not skip ahead: a failure in an
early tier makes later results hard to interpret.

Each case's printed steps are also embedded as comments in the temporary
`.strudel` buffer, so the instructions survive Neovim's alternate screen.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+ with the plugin on the runtime path. `:checkhealth strdl`
   confirms the runtime and visual state.
2. Local helper dependencies and vendored Strudel assets.
   `scripts/visual-session.sh`
   refuses to start when they are missing; run `make install-runtime` only with
   explicit approval, because it modifies the checkout and may use the network.
3. A local Chromium executable discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal (inside tmux,
   `allow-passthrough on`). Without a backend the session shows one non-modal
   notice and renders zero frames; record that as `skip`, not `fail`.
5. Audio consent is granted by default in the visual session. Painter cases need
   no playing set. Analyser cases (scope/spectrum) need one `:StrdlEval` after
   the opening refresh-only evaluation to start the set; a baseline frame before
   that is not a failure.

No script in this walk installs dependencies, contacts a network service, or
sends telemetry.

## 4. Procedure

From the repository root:

```sh
make multi-call-wizard      # node scripts/multi-call-wizard.mjs --run
```

The wizard prints the tier, case id, title, expected frame count and keys, and
every check step before Neovim opens, then repeats them after it closes.
`scripts/visual-session.sh` opens an isolated Neovim session, starts the hidden
runtime, and evaluates the temporary buffer once. In Neovim:

1. Wait for the "hidden runtime ready" notice.
2. Count the frames under the source line and compare them with `Expected
   frames`. For analyser cases, run `:StrdlEval` once to start a set first.
3. Scroll and re-evaluate as the numbered steps ask. Frames from several calls
   on one row must stay together and must not cover the next source line.
4. Return with `:q`. The wizard then asks for a verdict.

Useful flags:

```sh
node scripts/multi-call-wizard.mjs --list                    # list cases by tier
node scripts/multi-call-wizard.mjs --tier T3 --run           # one tier only
node scripts/multi-call-wizard.mjs --stress --run            # stress tier only
node scripts/multi-call-wizard.mjs --only M001 --run         # one case
node scripts/multi-call-wizard.mjs --resume --run            # skip previously passed cases
node scripts/multi-call-wizard.mjs --no-launch --run         # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, and
`[q]uit`. A note can be attached to any case; a failed case asks for a short
reason. Relaunching reopens the current case without recording a verdict or
moving on; with `--no-launch` it repeats the case details. Quitting early keeps
the results already recorded and `--resume --run` continues from the newest log.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/multi-call-wizard/results/` (gitignored). Every record carries
`version: "strdl/multi-call-wizard/1"`, an ISO timestamp, `case_id`, `status`,
and optional `note` / `title` / `tier` fields. Use `--results <path>` to write
to
a specific file and `--resume` to continue from the latest log. The
deterministic
test only checks that the result-log helpers are exported; it never reads a
human verdict as a pass condition.

## 6. Triage

- **Only one frame appears:** per-occurrence keying collapsed the calls on one
  row. Report the case id and how many frames were visible.
- **Space is reserved but no PNG appears:** run `:checkhealth strdl` and report
  the `Inline frames not placed` line. `offscreen`, `no_buffer`, `set_failed`
  and `suspended` are renderer-side causes. If the frame is reported as
  `placed`, the PNG itself is blank: compare the emitted frame payloads for
  the same pattern with the calls in the opposite order, and include the call
  order in the report.
- **Frames overlap or cover the next line:** the first operator M001 run found
  both piano rolls at the same screen row. `native_img` now puts each later call
  on a virtual line and its frame below that line, so re-walk M001 with
  `--only M001`; if it still overlaps, note the source row and the covered line.
- **Later calls still appear on the source row:** the virtual break uses a
  window-local conceal override that is restored when frames clear. Report the
  case id and whether `:set conceallevel?` changed during evaluation.
- **A nested call breaks inside its container:** for a call inside `.add(...)`,
  the virtual line must start at the enclosing call so the whole chained
  segment moves together. Inside `stack(...)`, the break belongs just after the
  comma separating the arguments, so the whole second argument moves to the new
  line. Report the case id and the exact text shown on the virtual line.
- **One frame keeps the previous case's pattern:** stale cache by widget key;
  note which frame was wrong after re-evaluation.
- **Two identical calls show different patterns:** captured patterns were
  mismatched to their keys; report the case id.
- **Analyser frame stays flat:** confirm `:StrdlEval` started a set after the
  opening refresh-only evaluation. If `make real-scope-waveform` also reports a
  flat frame, treat it as an environment/audio limitation and record `skip`.
- **Frames do not move after an insertion:** reserved-row extmarks lost their
  source row; note the rows before and after.

## 7. Relationship to other checks

- `make visual-matrix`: the six-widget, one-call-per-line v1.0.0 walk. Keep
  dense
  per-line cases here instead of expanding that matrix.
- `make scope-parity`: case S032 already covers two `_scope` calls on one line;
  this wizard widens that to every widget kind and combination.
- `tests/visual/widgets_spec.lua`: deterministic detection of two calls on one
  line from `tests/fixtures/inline/same-line-two.strudel`.
- `make real-engine-inline`: opt-in hidden Chromium check that real canvas PNGs
  are emitted; the real hidden-engine probes behind this catalog also confirmed
  the expected per-call widget keys.
