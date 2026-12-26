# ADR-0082: Opt-in live editor context writer for `strudel-mcp`

- **Status:** Accepted (2026-12-26). Implements the `strdl-nvim` half of
  `strudel-mcp` D-11 / R-13 as specified in
  [`../../strudel-mcp/docs/development/SESSION_CONTEXT_HANDOFF.md`](../../../strudel-mcp/docs/development/SESSION_CONTEXT_HANDOFF.md).
- **Date:** 2026-12-26
- **Relates to:** [ADR-0064](0064-opt-in-mcp-intelligence-client.md),
  [ADR-0024](0024-v1-api-stability.md),
  [ADR-0039](0039-offline-strudel-reference-data.md).

## Context

`strudel-mcp` exposes `strudel://session/{buffer,selection,diagnostics}`
resources backed by an allow-listed snapshot file configured through
`STRUDEL_MCP_CONTEXT_FILE`. It cannot see the active Neovim buffer on its own.
Without an editor-side writer, AI agents using MCP must be handed the active
line, selection and diagnostics manually, which breaks live-coding workflows.

The MCP client under `editor.mcp` is already opt-in and read-only (ADR-0064);
this decision adds a separate opt-in context producer without turning the
plugin into an MCP server or replacing LSP `K` hover / ADR-0039's offline
reference.

## Decision

Add `editor.mcp.context` (default `enable = false`) and a dedicated
`strdl.context_writer` module:

- When enabled, write an atomic (`0600`, temp + rename) JSON snapshot to
  `editor.mcp.context.path` or a per-user path under `stdpath('run')` on
  `TextChanged`, `TextChangedI`, `CursorMoved`, `CursorMovedI` and
  `DiagnosticChanged`, throttled to `throttle_ms` (default 250), with a
  heartbeat no older than 15 seconds while active.
- Allow-listed fields only: `uri`, `version`, `language_id`, UTF-16 `cursor`,
  optional UTF-16 `selection`, bounded `pattern_excerpt` (≤ 16,384 bytes,
  active line or selection only), ≤ 50 `diagnostics` (`severity`, `code`,
  `message`), and `captured_at_ms` (Unix epoch ms).
- Never write for unnamed or non-Strudel buffers; never read other files,
  environment variables, credentials or unrelated buffer text; never execute
  code or contact the network.
- On disable, `VimLeavePre` or re-setup, stop autocmds/timers and remove the
  snapshot file. Failures notify non-modally and are reported through
  `M.status()`; nothing is silently swallowed.

Users point `STRUDEL_MCP_CONTEXT_FILE` at the same path
(`editor.mcp.context.path`, or the derived
`stdpath('run')/strdl-mcp-context.json`) when launching `strudel-mcp`.

## Alternatives

- **Custom stdio JSON-RPC notifications** — rejected: changes the MCP wire
  contract, only works when `strdl-nvim` spawns the server, and risks
  compatibility with strict MCP clients.
- **Separate context daemon** — rejected: extra process, transport and
  privacy surface for an initial single-editor bridge.
- **No writer (manual paste)** — rejected: defeats live-coding assistance.

## Consequences

- Context sharing requires two explicit opt-ins: enabling the writer here and
  setting `STRUDEL_MCP_CONTEXT_FILE` for the MCP server.
- `strudel-mcp` rejects snapshots older than 30 seconds, so the 15-second
  heartbeat is required while a buffer is active.
- No new dependency, command, config version change or required-gate binary is
  introduced; deterministic specs use an injected clock/io seam or temp files.
- A companion interactive manual-testing wizard is deferred until the writer
  is available in a real Neovim session.

## Verification

- `NO_COLOR=1 make verify` (Lua syntax, deterministic specs, doc comments,
  strict JS types, 80-column Markdown, whitespace, structured health).
- New unit spec `tests/unit/context_writer_spec.lua` covers allow-listed
  schema, UTF-16 cursor/selection, bounded excerpt/diagnostics, `0600` atomic
  write, throttling/heartbeat, cleanup and failure reporting.
