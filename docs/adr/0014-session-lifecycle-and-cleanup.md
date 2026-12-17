# ADR-0014: Session lifecycle and cleanup

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Earlier plans conflated connecting, starting, and owning the hidden engine.
That makes cleanup ambiguous: disconnect could kill a process another buffer
still uses, and Quit was not clearly responsible for owned processes. A hidden
synced buffer was also considered, which would duplicate composition state and
complicate buffer ownership.

## Decision

- The default session name is `default`; multi-session semantics are deferred.
- `:StrdlStart` / `strdl.start()` owns the helper and Chromium and brings them
  to ready without starting audio.
- `:StrdlQuit` / `strdl.quit()` stops, closes, and kills processes owned by the
  session.
- `:StrdlConnect` attaches the transport; `:StrdlDisconnect` detaches it
  without killing owned processes.
- There is no hidden synced buffer. Evaluation carries the source `bufnr` in
  metadata and autocmd payloads.
- `VimLeavePre` cleanup is planned to reap owned processes and visual windows.
- `strdl.sessions()` is experimental until multi-session support is defined.

## Consequences

- Ownership is explicit: Start/Quit manage processes, Connect/Disconnect manage
  attachment.
- Detach/re-attach is safe for other buffers using the same session.
- Eval payloads identify their source buffer without a shadow buffer.
- Tests need fake process handles to verify cleanup on disconnect, quit, and
  `VimLeavePre`.

## Alternatives considered

- Hidden synced buffer: rejected because it duplicates state and obscures
  which buffer was evaluated.
- Kill-on-disconnect: rejected because it breaks detach/re-attach.
- Anonymous global session: rejected because named ownership is needed even
  before multi-session support.

## Related decisions

- [ADR-0008](0008-hidden-headless-engine.md) — hidden engine ownership.
- [ADR-0012](0012-explicit-autoplay-consent.md) — session-scoped grant.
- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — `bufnr` in eval.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — visual
  cleanup.
