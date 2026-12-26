# Built-in completion-on-typing (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`, `make verify` and CI never run the wizard. Deterministic structure
checks live in `tests/helper/completion-wizard.test.mjs`.

## 1. Purpose

`tests/unit/lsp_spec.lua` stubs insert mode to prove that the `TextChangedI`
trigger, throttle, comment/string exclusion and `LspDetach` cleanup are wired.
It cannot prove what a human sees in a real Neovim insert-mode session with the
published `strudel-lsp-server@1.8.0`: popup contents, menu flicker, duplicate
menus, or editor responsiveness while typing rapidly. This walk closes that
boundary.

The wizard opens an isolated dev session on a generated `.strudel` buffer with
numbered steps and repeatable commands embedded as comments, so instructions
survive Neovim's alternate screen. It never installs, downloads or builds
anything.

Option-key completion inside `{ ... }` is editor-side (ADR-0079
follow-up):
`strdl.completion` reads the shared `widget-options.json` schema generated from
curated visual widget params and documented option-object params for other
methods (including Hydra's `initHydra`, `lfo`, `env` and `print`), and feeds up
to seven option keys to Neovim's built-in `complete()`, excluding keys already
used in the current block so a comma after an option value reopens the dropdown
with the remaining keys.
`lsp.completion.widget_options` defaults to true. Typing `(`
closes the completion popup so signature help remains the single documentation
float; if personal plugins such as `noice.nvim` and `blink.cmp` both auto-open
signature help, disable one of them as described in
`docs/COMPLETION_DOC_MANUAL.md`.

Hydra generator methods such as `osc`, `shape` and `voronoi` take positional
arguments in the pinned `hydra-synth@1.4.0` (`osc(10, 0.1, 1.2)`), not object
options. They intentionally do not offer `{ key: value }` keys; typing `(`
shows their named parameters in signature help (for example
`osc(frequency, sync, offset)`) via `<leader>si` or your editor's signature
trigger. Only calls with real option objects (`initHydra({ ... })`,
`lfo({ ... })`, visual widgets, etc.) get option-key completion.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic trigger spec and inert health |
| T2 | identifier prefixes | 2 | bare `not` prefix and `identifier_trigger = false` opt-out |
| T3 | exclusions | 2 | strings/comments and member chains after `.` |
| T4 | lifecycle | 2 | `:StrdlRestartLsp` and live config toggle |
| STRESS | stress | 1 | rapid mixed typing with no flicker or freeze |

Total: **9 cases**, complexity 1–9. The deterministic spec asserts tier order,
increasing steps inside a tier, strictly increasing complexity across the walk
and that STRESS runs last. Do not skip ahead: an early failure makes later
verdicts hard to interpret.

## 3. Prerequisites (explicit, one-time)

1. Published `strudel-lsp-server@1.8.0` installed via `:StrdlBootstrap` (or on
   `PATH`), and `:checkhealth strdl` free of pin and LSP WARN lines.
2. Neovim 0.11+ with the plugin on `runtimepath`, as provided by
   `scripts/dev-session.sh`. No runtime helper, Chromium or audio device is
   needed for this walk.
3. C001 runs a deterministic Node spec only; C002–STRESS open the dev session.

A missing LSP server, slow terminal or unavailable dev session is an environment
`skip`, not a plugin failure. A invoked menu on every keystroke inside strings,
a duplicate or stuck popup, a missed `note` candidate on a valid prefix, or a
frozen editor is a real `fail`.

## 4. Procedure

From the repository root:

```sh
make completion-wizard
```

Each case prints its tier, title, numbered steps and expected check before the
launch and again after it closes. C001 runs its focused spec with inherited
output; C002–STRESS pass `STRDL_SESSION_FILE` and `STRDL_ROOT` to
`scripts/dev-session.sh`. Type the case's identifiers slowly in insert mode
(first waiting ~100 ms for the built-in throttle and defer) and compare the
popup against the case's `CHECK:` line.

Useful flags:

```sh
node scripts/completion-wizard.mjs --list
node scripts/completion-wizard.mjs --only C003 --run
node scripts/completion-wizard.mjs --tier T3 --run
node scripts/completion-wizard.mjs --resume --run
node scripts/completion-wizard.mjs --no-launch --results /tmp/opencode/completion.jsonl --run
```

`--run` requires a TTY. `--no-launch` repeats case details without starting
Neovim so responses can be rehearsed.

## 5. Response protocol

At each case the wizard prompts with `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`,
`[r]elaunch`, `[q]uit`:

- `p` / `pass` — observed behavior matches `CHECK:`.
- `f` / `fail` — plugin defect; enter a short reason when prompted.
- `s` / `skip` — environment limit (missing LSP, unsupported terminal); enter a
  short reason.
- `n` / `note` — observation that is neither pass nor fail; recorded with a
  note.
- `r` / `relaunch` — re-run the current case without recording a verdict.
- `q` / `quit` — stop early; verdicts already recorded are kept.

## 6. Result contract

Every `pass`, `fail`, `skip`, `note` verdict is appended as one JSON line to a
local timestamped file under `tests/fixtures/completion-wizard/results/` (or the
path given by `--results`):

```json
{"version":"strdl/completion-wizard/1","at":"2026-12-22T00:00:00.000Z","case_id":"C003-bare-prefix","title":"...","tier":"T2","status":"pass"}
```

`--resume` reads the latest log (or `--results`) and skips ids with `status:
"pass"`. Logs are local operator evidence and never gate CI.

## 7. Triage

| Observation | Likely cause | Action |
| --- | --- | --- |
| No popup on a bare `not` prefix | LSP not attached, `identifier_trigger = false`, or a third-party completion engine with `pumvisible() == 1` | Check `:checkhealth strdl`, `vim.g.loaded_*`, `:lua print(require('strdl.config').get().lsp.completion.identifier_trigger)`; record `skip` for an unsupported environment, `fail` if config is enabled and the LSP is attached |
| Popup opens inside a string or comment | Tree-sitter parser absent and line heuristic missed the case | Capture the line and parser status; `fail` with repro |
| Duplicate menu or flicker after `.` | Member prefix not excluded or competing completion plugin | Check conflict notes in health; `fail` with repro if no competing engine |
| Menu never clears after `:StrdlRestartLsp` | `LspDetach` cleanup did not remove the old autocmd | `fail` with the exact restart sequence |
| Popup lags or editor freezes while typing | Throttle/defer regression | `fail` with approximate typing rate and buffer size |

Related: [`USER_MANUAL.md`](USER_MANUAL.md) §5.2,
[`docs/archive/ROADMAP-2026-12-22-r116.md`](archive/ROADMAP-2026-12-22-r116.md).
