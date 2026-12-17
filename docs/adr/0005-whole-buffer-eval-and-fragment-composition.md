# ADR-0005: Whole-buffer evaluation by default, explicit fragment composition

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Strudel's own CodeMirror editor evaluates the entire document.
`repl.evaluate(code, autostart = true, shouldHush = true)` calls `hush()` by
default, clearing named patterns. Partial evaluation is possible through the
low-level API but requires the caller to supply needed declarations and to avoid
wiping unrelated `$:` patterns. Replacing a pattern while the scheduler runs
does not reset the clock.

## Decision

- Default and recommended eval scope: `buffer`. A no-argument `:StrdlEval` or
  `strdl.eval()` uses `buffer`; the `<leader>se` mapping explicitly uses `auto`.
- Node, line, and selection scopes are explicit advanced actions. Eval supports
  an explicit source `bufnr`; omitted `bufnr` means the current buffer.
- Fragment code is composed by the plugin with `fragment_context`:
  - `none`: target text only.
  - `definitions`: top-level declarations/imports plus target text (default).
  - `full`: whole document with target treated as active expression.
- Fragment eval uses `should_hush = false`; whole-buffer eval uses `true`.
- If a fragment cannot be composed reliably, fall back to whole-buffer eval and
  notify the user.
- Auto-eval is opt-in, debounced, and uses the same safety checks. Its mode is
  `refresh_only` by default, with `autostart` as an explicit alternative.
- In-flight evals use `latest` semantics; history is bounded at 200 entries.
- Auto-eval is canceled on `BufLeave`, `FocusLost`, panic, stop, and error.

## Consequences

- Behavior matches Strudel's native model and avoids surprises during a set.
- Fragment support needs substantial tests for declarations, imports, and `$:`
  labels.
- Users who expect "evaluate line under cursor" must opt into an advanced
  mapping.
- Clock continuity is preserved when replacing patterns.

## Alternatives considered

- Make node-under-cursor the primary action: rejected because fragment semantics
  are not native and can silently lose scope.
- Make auto-eval the default: rejected as musically risky.
- Never support fragments: rejected because structure-aware evaluation is a key
  live-coding advantage.

## Related decisions

- Refined by [ADR-0015](0015-evaluation-policy-and-api-parity.md), which fixes
  no-argument eval, mappings, in-flight policy, history bounds, and API parity.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — session and `bufnr`
  ownership.
