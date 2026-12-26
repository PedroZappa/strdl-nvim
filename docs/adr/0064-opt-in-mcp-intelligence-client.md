# ADR-0064: Opt-in MCP intelligence client

- **Status:** Accepted (2026-12-21). Records the R-115 decision; it authorizes
  no install, vendoring, pin change or automatic process start.
- **Date:** 2026-12-21
- **Relates to:** [ADR-0023](0023-opt-in-tooling-bootstrap.md),
  [ADR-0024](0024-v1-api-stability.md),
  [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md),
  [ADR-0039](0039-offline-strudel-reference-data.md).

## Context

The sibling `strudel-mcp` project is an AGPL-3.0-or-later Rust stdio server that
exposes Strudel documentation lookup and structural source inspection through
newline-delimited JSON-RPC 2.0. The plugin already has a deterministic offline
reference (ADR-0039), so this server is additional opt-in intelligence, not a
replacement for the offline data or the LSP. Editors should be able to use it
without turning the plugin into a language server or making a stable feature
depend on an external binary.

## Decision

Add a default-off client under `editor.mcp`. `setup()` records the settings but
never spawns a process; the first read-only request lazily starts the configured
binary over stdio with no shell. The first milestone exposes exactly two tools,
`strudel_lookup` and `strudel_inspect`, through `strdl.mcp.lookup/inspect` and
thin `:StrdlMcpLookup` / `:StrdlMcpInspect` commands. Neither tool writes a
buffer, evaluates code or changes editor state.

The client uses JSON-RPC 2.0 with an `initialize` handshake, monotonic request
ids, a per-request timeout, bounded outstanding requests, line-buffered stdout
parsing and explicit error tables. A missing binary, protocol error, timeout or
server exit is reported as a non-modal notice and leaves editing, LSP, runtime
and visuals untouched. The server binary is never installed, downloaded,
vendored or added to the required test gate; no `config_version`, helper
`strdl/1` envelope, dependency pin or protocol constant changes.

## Amendment (2026-12-26, R-137)

Phase 3 adds read-only `resources/list` and `resources/read` support
(`strdl.mcp.list_resources/read_resource/doc`, `strdl.mcp_doc` and
`:StrdlMcpDoc <id|uri>`) under the same `editor.mcp` opt-in gate, handshake,
timeout and explicit error-table rules. Full guide prose renders in a bounded,
read-only float with sources and attribution; no Atlas data is vendored into
Lua, no code is evaluated, and `K` hover plus the offline reference remain
authoritative.

## Rationale

Lookup and inspection are read-only and map to existing domain types in the
server, so they deliver value without a buffer-write consent boundary. Keeping
the client off until first use preserves cheap, side-effect-free `setup()` and
ADR-0023 provisioning rules. Invoking an external binary avoids vendoring its
AGPL-3.0-or-later code; the plugin remains AGPL-3.0-or-later and no source is
copied across the boundary.

## Alternatives

- **Document-only agent tooling** — rejected: it improves agent workflows but
  adds nothing for Neovim users.
- **Replace the offline reference with MCP lookups** — rejected: it makes a
  stable, provenance-tagged feature depend on an external binary (ADR-0039).
- **Include validate, diagnostics, explain and format now** — rejected: these
  overlap the pinned LSP and the formatter would need a buffer-write gate.
- **Spawn during `setup()` ** — rejected: it breaks the side-effect-free setup
  contract and would start a process for users who never call MCP tools.

## Consequences

- `editor.mcp.enable` defaults to `false`; enabling without `command` is a
  validation error, so the machine-specific binary path stays in local config.
- The Lua API is additive under ADR-0024; commands remain thin wrappers and
  return bounded, structured summaries rather than raw JSON dumps.
- Deterministic tests inject a fake JSON-RPC transport; the Rust binary is
  never required by `tests/run.sh`, `make check`, `make verify` or CI.
- A later ADR is required before adding writing tools, bundling the server or
  changing any compatibility pin.
