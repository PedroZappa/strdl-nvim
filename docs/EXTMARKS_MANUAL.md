# Progressive current-note extmark walk (manual)

**Status:** opt-in, human-executed procedure. The catalog, generated buffers and
probe are committed; the verdicts are recorded locally by the person running
them. This document owns the tier definition, response protocol, and result
contract. It is **not** a required gate: `tests/run.sh`, `make check`,
`make verify`, and CI never open Neovim or run the wizard. The deterministic
structure checks live in `tests/helper/extmarks-wizard.test.mjs`.

## 1. Purpose

The current-note highlight is an editor decoration: `pattern_events` source
ranges are resolved through `strdl.source_map` and applied as extmarks in the
`strdl_source_highlight` namespace (ADR-0045, ADR-0046). Only the token that is
actually sounding is filled, never a whole quoted mini-notation string.

Deterministic specs prove the plumbing with fake events and a handful of real
offsets. They cannot prove how a live pattern behaves across a full cycle, or
that a repeated count, a chained method argument, or a variable definition does
not steal the mark from the sounding token. This walk closes that human-visible
boundary one step at a time, using mini notation directly in calls first and in
variables later.

Every case renders the exact tokens a mark may cover (`Expected mark tokens`)
and the tokens that must never be marked (`Must never mark`). The generated
`:StrdlExtmarkProbe` command dumps the live marks as 1-based row, 0-based column
span, covered token text and highlight group, so a verdict is auditable rather
than a vague "looks right".

A 2026-12-15 operator run found two sound issues that were not extmark
failures: E021 fed chord symbols to `note()`, which Strudel reads as the very
high note `G7` plus three invalid notes, and E034 did the same through a
variable with a low gain, so no chord sounded. Both cases now use
`.voicing().s("sawtooth")` with an audible gain. The opt-in
[`CHORD_AUDIO_PARITY_MANUAL.md`](CHORD_AUDIO_PARITY_MANUAL.md) walk covers those
cases
and their adjacent T3/T4 cases with sound checks as well as marks.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | direct single tokens | 5 | plain notes, chord, alternation, repeat count, rest |
| T2 | direct combinations | 5 | grouped repeat, nested brackets, alternating groups, subdivision, numeric |
| T3 | calls with chains | 6 | samples, chord symbols, colour, gain, sample override, comma stack |
| T4 | variables | 6 | string, pattern, two variables, fragment definitions, chain, drum variable |
| T5 | edit and lifecycle | 4 | re-evaluation, scrolling, line insertion, visual toggle |
| STRESS | stress | 4 | dense line, four variables, repeat counts, non-ASCII duplicate lines |

Total: **30 cases**. The deterministic test asserts that tier order is
`T1 → T2 → T3 → T4 → T5 → STRESS`, that steps increase inside each tier, that
the complexity annotation increases strictly across the whole walk, and that
every stress case is more complex than every earlier case. Do not skip ahead:
a failure in an early tier makes later results hard to interpret.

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
4. Audio consent is granted by default and the opening evaluation is
   refresh-only; it still feeds `pattern_events`, so marks move. If a case shows
   no marks at all, run `:StrdlEval` once to start a set before recording
   `skip`.

A missing backend gives one non-modal notice and no images; it does not block
source extmarks. Record an environment limitation as `skip`, not `fail`.

## 4. Procedure

From the repository root:

```sh
make extmarks-wizard          # node scripts/extmarks-wizard.mjs --run
```

The wizard prints the tier, case id, title, expected and forbidden tokens and
every check step before Neovim opens, then repeats them after it closes.
`scripts/visual-session.sh` opens an isolated Neovim session, starts the hidden
runtime, evaluates the temporary buffer once, and loads the generated probe.
In Neovim:

1. Wait for the "hidden runtime ready" notice.
2. Run `:StrdlExtmarkProbe` four times, roughly one per cycle, and compare each
   row, column span and token with the `Expected mark tokens` comment.
3. Follow the numbered steps printed for the case. Some cases ask you to edit a
   token, insert a line, scroll, or run `:StrdlVisual off` / `on` and
   `:StrdlEval` again.
4. Return with `:q`. The wizard then asks for a verdict.

Probe output example:

```
[extmark probe] 2 marks: L1 c6..8 "c4" StrdlVisualSource_ff0000, L1 c12..14 "g4" StrdlVisualSource
```

Rows are 1-based, columns 0-based. One mark per sounding token is expected;
several marks can coexist when notes sustain. A mark on a repeat count, a
method argument, a comment, or a whole quoted string is a failure.

Useful flags:

```sh
node scripts/extmarks-wizard.mjs --list                    # list cases by tier
node scripts/extmarks-wizard.mjs --tier T4 --run           # one tier only
node scripts/extmarks-wizard.mjs --stress --run            # stress tier only
node scripts/extmarks-wizard.mjs --only E004 --run         # one case
node scripts/extmarks-wizard.mjs --resume --run            # skip previously passed cases
node scripts/extmarks-wizard.mjs --no-launch --run         # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, and
`[q]uit`. A note can be attached to any case; a failed case asks for a short
reason. Relaunching reopens the current case without recording a verdict or
moving on; with `--no-launch` it repeats the case details. Quitting early keeps
the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/extmarks-wizard/results/` (gitignored). Every record carries
`version: "strdl/extmarks-wizard/1"`, an ISO timestamp, `case_id`, `status`, and
optional `note` / `title` / `tier` fields. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test only checks that the result-log helpers are exported; it never reads a
human verdict as a pass condition.

## 6. Triage

- **No marks at all:** run `:StrdlEval` to start a set (audio is already
  granted),
  then probe again. Empty still means the native stream or the `StrdlEvalPre`
  anchor
  is missing; record `skip` for an environment issue, `fail` for a healthy
  runtime that emits no events.
- **Mark on a repeat count, divisor or sample argument:** `selectMiniLocation`
  lost the transpiler `miniLocations` preference. Attach the probe row, columns
  and token to the result note.
- **Mark on a chained argument:** the hap carried a `.color()`, `.gain()`, or
  `.s()` location before the mini-notation leaf. Report the case id.
- **Variable mark on the call line:** the `source_map` anchor or fragment
  definition offset is wrong; note both the reported row and the definition row.
- **Mark on the wrong duplicate line:** the generated `stack(...)` offset map
  assigned two identical lines to the first one; report both rows.
- **Marks stay on the old row or land on an inserted comment:** a source anchor
  or one of its per-code-line marks is no longer following edits. Report the
  probe row before and after the insertion, and whether the insertion was above
  the code or inside the evaluated range.
- **Later notes never light in a dense case:** the helper caps a batch at 64
  events over a four-cycle window, so more than 16 repeated haps per cycle drop
  later tokens before placement. The catalog keeps repeat sums inside that
  bound; an out-of-cap pattern is a case design issue, not a placement bug.
- **Marks drift after edit or scroll without an insertion:** lifecycle or
  extmark anchoring regressed; note the reported rows before and after.
- **Stale marks after `:StrdlVisual off` :** the gate did not clear the
  provider;
  note the probe count while visuals were off.

## 7. Relationship to other checks

- `make test` / `make check` / `make verify`: deterministic Lua and Node helper
  specs only. They cover event filtering, exact range mapping, bounded groups,
  source-offset translation, mini-location selection, and this wizard's catalog
  structure.
- `tests/visual/source_highlight_spec.lua`: fails-first regressions for active
  filtering, utf8 offsets, fragment definitions and fast-event deferral.
- `make dev-session` / `make visual-session`: general interactive sessions; this
  walk reuses `scripts/visual-session.sh` with a generated probe for repeatable
  extmark inspection.
- `make real-engine-inline` and `make real-engine-smoke`: opt-in hidden Chromium
  checks that real evaluation produces events; this wizard is the human verdict
  on where their extmarks land.
