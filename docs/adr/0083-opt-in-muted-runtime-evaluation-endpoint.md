# ADR-0083: Opt-in muted runtime evaluation endpoint for `strdl-mcp`

- **Status:** Accepted (2026-12-26). Companion to `strudel-mcp` ADR D-12,
  with operator-approved options 1A + 2A + 3A. Amends the MCP boundary of
  [ADR-0064](0064-opt-in-mcp-intelligence-client.md) narrowly for muted,
  opt-in runtime evaluation; [ADR-0082](0082-live-editor-context-writer.md)
  is unchanged.
- **Date:** 2026-12-26
- **Relates to:** [ADR-0008](0008-audio-consent.md),
  [ADR-0012](0012-autoplay-consent.md),
  [ADR-0064](0064-opt-in-mcp-intelligence-client.md),
  [ADR-0071](0071-chromium-launch-policy.md),
  [ADR-0082](0082-live-editor-context-writer.md).

## Context

`strdl.nvim`'s hidden Node + Chromium helper is the only authoritative Strudel
evaluator in this ecosystem, with audio consent (ADR-0008/0012) and a strict
launch policy (ADR-0071: no CDP listeners, no sandbox-weakening flags,
loopback-only page). `strudel-mcp` exposes read-only static intelligence and,
under ADR-0082, an opt-in snapshot of live editor context, but cannot answer
what events a pattern actually plays without executing user JavaScript.

`strudel-mcp` AGENTS.md §9 forbids arbitrary code execution in that server and
requires any future runtime integration to be a separate, isolated subsystem
with explicit security requirements. Its draft ADR D-12 proposes reusing this
helper (A1) for **muted, read-only event analysis only**, rather than building
a second evaluator or transferring audio consent to MCP clients.

## Decision (proposed)

Add an opt-in `editor.mcp.runtime_eval` subtree (default `enable = false`) and
a bounded `evaluate_muted` capability to the existing hidden helper, reachable
only over its current local channel:

- Never start audio, never satisfy or weaken `:StrdlEnableAudio` consent, and
  never expose a general `evaluate` or shell capability to MCP callers.
- Require an explicit per-session execution grant from the Neovim operator,
  separate from `editor.mcp.enable` and `editor.mcp.context.enable`, with
  revocation on disable, session end and `VimLeavePre`.
- **Endpoint discovery (1A):** `editor.mcp.runtime_eval.endpoint` selects a
  loopback address (default off); its value is shown in `:checkhealth strdl`
  and exported as `STRUDEL_MCP_RUNTIME_ENDPOINT` by the dev session for the
  operator to pass to `strudel-mcp`. No arbitrary file reads or discovery.
- **Grant token (2A):** `:StrdlGrantMcpEval` generates a random, session-scoped
  token authorizing muted read-only event analysis only, with an idle TTL
  (`editor.mcp.runtime_eval.grant_ttl_ms`, default 300000 ms), never logged.
  `:StrdlRevokeMcpEval`, `VimLeavePre` and disabling
  `editor.mcp.runtime_eval` revoke it immediately.
- Accept only bounded framed requests: source text, `max_events`, `max_ms` and
  a valid grant token. Return bounded event summaries, cycle duration,
  `truncated`, `runtime_version`, `evaluated: true`, `audible: false`.
- Enforce ADR-0071 flag policy and the existing helper bounds; never pass
  environment variables, credentials, arbitrary filesystem paths or
  user-supplied Chromium/Node flags into evaluated code.
- **Network sample maps (3A):** block network sample maps during muted
  evaluation; return an explicit structured `network_samples_blocked` note with
  bounded partial results when source references a network URL. Never fail
  silently or claim complete events.
- Cancel and reap in-flight muted evaluations on re-evaluation, stop, hush,
  `VimLeavePre` and grant revocation. Report explicit structured errors for
  denied consent, timeout, invalid payload and sandbox failure; never silently
  return an empty event list.

## Alternatives

- **Expose full audible `evaluate` to MCP** — rejected: transfers audio
  consent and playback control outside the editor, weakening ADR-0008/0012.
- **Spawn a second helper process for MCP** — rejected: duplicates
  bootstrap, isolation policy and Chromium lifecycle.
- **No endpoint (keep A4)** — remains the accepted status quo; agents cannot
  verify event output directly.

## Consequences

- The helper's `strdl/1` capability contract gains one opt-in, muted,
  read-only method; `checkhealth` and deterministic specs must pin its
  default-off state and bounds.
- `strudel-mcp` must accept ADR D-12 and implement the `PatternRuntime` side
  before this endpoint has a consumer; both ADRs are accepted together or
  neither is.
- Consent commands, endpoint discovery and network-sample-map policy are
  resolved above (1A + 2A + 3A); implementation proceeds in verified phases.

## Verification (when accepted)

- `NO_COLOR=1 make verify` with new deterministic specs for default-off
  config, grant lifecycle, bounds, cancellation, muted-only enforcement,
  network-map refusal and structured failures.
- Opt-in real helper test with an explicit grant, confirming no audio starts
  and no CDP listener or sandbox-weakening flag is used.
- Security review of both ADRs and the implemented contract before enabling.
