# ADR-0015: Evaluation policy and API/command parity

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Documentation, mappings, and proposed signatures disagreed about the default
eval scope and auto-eval behavior. A no-argument eval that resolved to `auto`
could silently change a set, while unbounded history and multiple in-flight
evals made failures hard to diagnose. Commands and the Lua API also risked
drifting apart.

## Decision

- No-argument `:StrdlEval` and `strdl.eval()` mean scope `buffer`;
  `<leader>se` passes scope `auto` explicitly.
- `strdl.eval({ scope, bufnr })` supports an explicit source buffer; omitted
  `bufnr` means the current buffer.
- `runtime.eval.auto_eval_mode` is `'refresh_only'` (default) or
  `'autostart'`; `'refresh_only'` never starts playback.
- `runtime.eval.in_flight = 'latest'`: newer queued work supersedes older
  pending work.
- Eval history is bounded by `runtime.history.max_entries = 200`.
- Auto-eval is canceled on `BufLeave`, `FocusLost`, panic, stop, and error.
- Tempo mapping prefills `:StrdlTempo {bpm}`; the command remains explicit.
- The whole-buffer `should_hush = true` / fragment `should_hush = false` policy
  from [ADR-0005](0005-whole-buffer-eval-and-fragment-composition.md) is kept.
- References use `grr` (Neovim's built-in); no bare `gr` mapping is planned.
- Commands are planned thin wrappers over a canonical API including setup,
  eval, stop, pause, hush, panic, tempo, mute, start, quit, connect,
  disconnect, grant_autoplay, visual.show/stop/status/summary/snapshot,
  snippets.pick/available/register_dirs, logs, status, sessions, perf,
  restart_lsp, toggle_auto_eval, history, info, health, and health_report.
- New commands include `:StrdlEnableAudio`, `:StrdlVisualSummary`,
  `:StrdlVisualSnapshot [path]`, `:StrdlPerf`, `:StrdlTutorial`, and bare
  `:Strdl`; `:StrdlHealth` aliases `:checkhealth strdl`.

## Consequences

- A bare eval always takes the canonical Strudel path; the leader mapping is
  the explicit fragment path.
- Bounded history and latest-in-flight prevent unbounded memory and stale
  evaluation.
- The five planned user autocommands keep fixed payload schemas; safety and
  consent outcomes are structured `StrdlLog` entries instead of new events.
- Command and API tests can assert one-to-one routing.

## Alternatives considered

- No-argument `auto` eval: rejected as musically surprising.
- Unbounded history or queue-all evals: rejected for memory and latency risk.
- Separate command-only logic: rejected because it invites behavior drift.

## Related decisions

- [ADR-0005](0005-whole-buffer-eval-and-fragment-composition.md) — refined here.
- [ADR-0011](0011-telescope-snippets-extension.md) — picker action parity.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — `bufnr` and session
  ownership.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — visual
  API namespace.
