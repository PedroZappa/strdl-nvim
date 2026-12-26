# ADR-0083: Opt-in muted runtime evaluation endpoint for `strdl-mcp`

- **Status:** Accepted (2026-12-26), **revised after Phase 0 security review**
  with operator-approved options 1A + 2A + 3A. Companion to `strudel-mcp`
  ADR D-12; narrowly amends the MCP boundary of
  [ADR-0064](0064-opt-in-mcp-intelligence-client.md) for isolated muted
  runtime evaluation. [ADR-0082](0082-live-editor-context-writer.md) is
  unchanged.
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
with explicit security requirements. A Phase 0 security review of the initial
A1 draft found five high-severity gaps: the existing Chromium page is unmuted
(`browser.mjs` removes `--mute-audio`), network egress is unrestricted,
Node `exposeFunction` bindings and same-user privileges are reachable from
evaluated JS, the renderer cannot be cancelled and shares the operator's REPL,
and storing the grant in the ADR-0082 snapshot permits same-user theft.

## Decision (revised)

Add an opt-in `editor.mcp.runtime_eval` subtree (default `enable = false`) and
a `evaluate_muted` capability served by a **dedicated isolated muted Chromium
process**, separate from the operator's audio-consented REPL page:

- **Enforced mute:** pinned Playwright bundled Chromium launched with forced
  `--mute-audio`, counter to Playwright's autoplay default, and a strict flag
  allowlist ignoring operator `launch_args`, `chromium`, `url`, `soundfonts`
  and `websocket` overrides; feature disables for MIDI/HID/USB/serial/
  Bluetooth/capture; playback entrypoints stripped from the muted eval scope.
  Never start audio or weaken `:StrdlEnableAudio` consent; `audible: false`
  derives from enforced configuration (verified as no audible output, not an
  assumed `AudioContext` state).
- **No host bindings / egress denial:** no `page.exposeFunction` or
  `addInitScript` Node bridges, sanitized `env` allowlist, restricted
  cwd/temp, pinned JS heap flag, `serviceWorkers: 'block'`,
  `acceptDownloads: false`, `context.route('**/*')` and `routeWebSocket`
  abort, CSP (`connect-src 'none'`, `worker-src 'none'`, `form-action
  'none'`), local-asset-only navigation, `sample_maps=0` and
  `--host-resolver-rules="MAP * 0.0.0.0, EXCLUDE 127.0.0.1"` and
  `--force-webrtc-ip-handling-policy=disable_non_proxied_udp`. Static URL
  detection is only a coarse prefilter, never a security control.
- **Hard-kill cancellation:** timeout, stop, hush, `VimLeavePre` or grant
  revocation kills the whole process group (`SIGTERM`→`SIGKILL`), reaps and
  respawns with exponential backoff and a failure threshold; no shared REPL
  state and no persisted timers.
- **Endpoint discovery (1A, N-1):** `editor.mcp.runtime_eval.endpoint` selects
  a raw TCP NDJSON endpoint `127.0.0.1:<port>` (default off), shown in
  `:checkhealth strdl` and exported as `STRUDEL_MCP_RUNTIME_ENDPOINT` by the
  dev session. No `http://` scheme, arbitrary file reads, `localhost`, IPv6
  aliases, userinfo, path or query.
- **Grant token (2A, N-2):** `:StrdlGrantMcpEval` generates a random 256-bit,
  session-scoped token for muted read-only event analysis only, with an
  **absolute** expiry ≤ 60 s, never logged or passed in env/argv. Stored in a
  dedicated `0600` file in a `0700` directory, not the ADR-0082 context
  snapshot; read with `O_NOFOLLOW|O_CLOEXEC` and `fstat` checks on the fd.
  `:StrdlRevokeMcpEval`, `VimLeavePre` and disabling
  `editor.mcp.runtime_eval` unlink + atomically clear it, rotate the
  listening socket and increment a generation epoch. Same-UID processes are
  explicitly out of scope (they already control the editor session and helper
  stdio); cross-user isolation and listener-side expiry still apply.
- **Listener caps:** ≤ 64 KiB line before parsing, ≤ 4 concurrent
  connections, ≤ 5 s idle read, ≤ 2 requests/connection, ≤ 10 requests/s,
  JSON depth ≤ 8, invalid-token backoff, constant-time token comparison.
- **Contract:** bounded NDJSON requests (`source`, `max_events`, `max_ms`,
  `token`, `generation`) return bounded event summaries, cycle duration,
  `truncated`, `runtime_version`, `evaluated: true`, `audible: false`. Static
  prefilter rejection is an explicit `network_samples_blocked` error with
  `evaluated: false`; browser-level egress blocking reports
  `network_samples_blocked: true` with bounded partial events and
  `truncated: true`. Structured errors for denied consent, expired token,
  stale generation, timeout, sandbox failure and invalid parameters; never
  an empty silent success. An explicit `revoke` control method with ack
  completes revocation before it is reported.

## Alternatives

- **Expose full audible `evaluate` to MCP** — rejected: transfers audio
  consent and playback control outside the editor, weakening ADR-0008/0012.
- **Reuse the existing operator REPL page/listener** — rejected by Phase 0
  security review (F-1..F-5): unmuted, network-capable, Node-bound and
  uncancellable.
- **No endpoint (keep A4)** — remains fully supported when disabled; agents
  cannot verify event output directly.

## Consequences

- A dedicated muted helper process and loopback listener are added under
  strict policy; `checkhealth` and deterministic specs pin default-off state,
  bounds and absence of forbidden flags or bindings.
- `strudel-mcp` implements the amended D-12 `PatternRuntime` side; both ADRs
  are accepted together or neither is.
- Implementation proceeds only through the gated phases in
  `../../strudel-mcp/docs/development/RUNTIME_A1_PLAN.md`.

## Verification (when implemented)

- `NO_COLOR=1 make verify` with deterministic specs for default-off config,
  absolute grant TTL and synchronous revocation, bounds, listener caps,
  hard-kill cancellation, muted-only enforcement, network-map refusal and
  structured failures.
- Opt-in real helper test with an explicit grant where source calls `.play()`,
  `initAudio()`, `fetch()`, `WebSocket` and an obfuscated URL: assert no
  audible output, `--mute-audio` is present, no `exposeFunction` or
  `addInitScript` Node bindings exist, all egress is aborted at the browser
  layer, and the operator REPL stays available after a busy-loop timeout with
  no orphan processes.
- Security review of the implementation before enabling by default.
