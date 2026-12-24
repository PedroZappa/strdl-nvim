# Labelled-pattern evaluation (manual)

**Status:** opt-in, human-executed procedure. The catalog, probe and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`, `make verify` and CI never run the wizard. Deterministic structure
checks live in `tests/helper/label-eval-manual.test.mjs`.

## 1. Purpose

The deterministic gate proves that `combinePatternLines()` passes `$:` and
`$name:` buffers through unchanged. It cannot prove that a real Neovim session
with a hidden Chromium and the pinned Strudel assets actually evaluates those
buffers, starts a set with audio consent, or leaves the editor responsive. This
walk closes that boundary.

The wizard does not install, download or build anything. It opens an isolated
dev session on a generated case buffer and loads
`tests/integration/label_eval_probe.lua`, which starts the runtime, grants
audio consent, evaluates the buffer a bounded number of times and prints
`LABEL_WALK` lines. The probe never writes to the buffer.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic composition specs and inert health |
| T2 | single pattern | 2 | unlabelled and labelled one-line buffers |
| T3 | multi-statement | 2 | `setcpm(30)` plus a label, then named labels |
| T4 | lifecycle | 1 | repeated evaluation, stop and buffer integrity |
| STRESS | stress | 1 | three queued evaluations with editing |

Total: **8 cases**. The deterministic spec asserts tier order, increasing steps
inside a tier, strictly increasing complexity across the walk and that STRESS
runs last. Do not skip ahead: an early failure makes later verdicts hard to
interpret. Every case's steps and repeatable commands are embedded as comments
in its generated `.strudel` buffer, so the instructions survive Neovim's
alternate screen. Cases that open Neovim put their in-editor commands at the top
of that buffer.

## 3. Prerequisites (explicit, one-time)

1. Run `make install-runtime` once. It installs the helper npm dependencies and
   vendors the local Strudel bundles. The dev session refuses to start if they
   are missing; that is an environment `skip`, not a plugin failure.
2. A local Chromium on `PATH` or via `CHROMIUM_PATH`. Audio playback also needs
   a working local output device. A missing browser or device gives `skip`.
3. Neovim 0.11+ with the plugin on `runtimepath`, as provided by
   `scripts/dev-session.sh`.
4. Confirm `:checkhealth strdl` succeeds before the walk and record any WARN
   line. A pin mismatch, missing helper dependency or missing parser should be
   fixed before treating a case as a failure.
5. L001 runs a deterministic Node command only; it needs no runtime.

A missing asset, browser, audio device or slow machine gives `skip`, not
`fail`. A syntax error after a labelled evaluation, a structured protocol error
that is never surfaced, a mutated buffer or a frozen editor is a real failure.

## 4. Procedure

From the repository root:

```sh
make label-eval-manual
```

L001 runs its focused helper spec with inherited output. L002–STRESS open an
isolated Neovim dev session on the generated case buffer, not the demo pattern:
the wizard passes `STRDL_SESSION_FILE`, the selected mode as
`STRDL_LABEL_MODE` and the repository root as `STRDL_ROOT`. The probe is loaded
with `:luafile` and an absolute path printed in the case buffer. The wizard
exports `STRDL_SESSION_NO_AUTOSTART=1` so the dev session's `VimEnter` callback
does not start the runtime behind the probe's back; `L002` therefore observes
`state=absent` until the operator acts. Each mode prints one or more bounded
`LABEL_WALK` lines, starting with `stage=loaded` so a successful probe load is
distinguishable from a command error. Case details print before the launch and
again after it closes, because the alternate screen can erase the first print.

If `:luafile` reports `No such file or directory` or `E484`, type the absolute
command printed at the top of the generated case buffer; a relative path such as
`tests/integration/label_eval_probe.lua` can fail when the editor's working
directory differs from the repository root. Identical ENOENT notes on several
consecutive cases point to command entry rather than a case-specific defect:
copy the exact absolute command from the case buffer and record the full error
line if the problem persists.

Useful flags:

```sh
node scripts/label-eval-manual.mjs --list                   # cases by tier
node scripts/label-eval-manual.mjs --only L005 --run         # focus one case
node scripts/label-eval-manual.mjs --tier T3 --run           # multi-statement tier
node scripts/label-eval-manual.mjs --resume --run            # skip earlier passes
node scripts/label-eval-manual.mjs --no-launch --run         # record without launching
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch` and `[q]uit`.
A note may be attached to any case; a failed case asks for a short reason.
Relaunch re-runs the current case without advancing; with `--no-launch` it
repeats the details. Quitting early keeps the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/label-eval-manual/results/` (gitignored). Records carry a
version, an ISO timestamp, `case_id`, `status`, and optional `title`, `tier` and
`note`. Agent-authored verdicts are not accepted: a person at the terminal must
supply them. The operator hands the log back after the walk.

## 6. Triage

- `L001` fails: the deterministic regression is broken; stop and fix it before
  any real case.
- `L002` starts a runtime or reports a non-absent state: setup has an unexpected
  side effect. A `No such file or directory` / `E484` error on `:luafile` means
  the probe path was not the absolute command printed in the case buffer;
  capture the exact error text if it persists with that command.
- `L003` /`L004` fail with `Unexpected token`: composition regressed for the
  simplest labelled and unlabelled buffers.
- `L005` fails: the originally reported `setcpm` plus label case is not fixed.
  `Unexpected token` means composition wrapped the label; `s(...).p is not a
  function` means evaluation resolved against a second Strudel core whose
  Pattern class has no `.p`. Check the `LABEL_WALK` error code and any WARN
  line.
- `L006` fails: declarations or named labels are being rewritten incorrectly.
- `L007` fails: cleanup or repeated evaluation leaves stale state.
- `STRESS` fails: report whether the editor froze or a syntax error appeared;
  both are real failures, while a missing audio device stays a `skip`.

Record the exact observation in the verdict note, then link the result log from
`docs/TEST_PLAN.md` when the walk is complete.
