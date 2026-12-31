# ADR-0083: Opt-in muted runtime evaluation endpoint for `strdl-mcp`

- **Status:** Accepted (2026-12-26), **revised after Phase 0 security review**
  with operator-approved options 1A + 2A + 3A. Companion to `strudel-mcp`
  ADR D-12; narrowly amends the MCP boundary of
  [ADR-0064](0064-opt-in-mcp-intelligence-client.md) for isolated muted
  runtime evaluation. [ADR-0082](0082-live-editor-context-writer.md) is
  unchanged.
- **Date:** 2026-12-26
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0012](0012-explicit-autoplay-consent.md),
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

## Audit findings and residual risk (2026-12-28)

The implementation of this ADR was audited internally on 2026-12-27; findings
F-1..F-10 and their fixes are recorded in `strudel-mcp`
`docs/development/RUNTIME_A1_PLAN.md` (Phase 4) and in this repository's
commits `31c0fcc`, `f4978b4` and `f3b5182`. They are recorded here so the
security record lives with the accepted decision, not only in the roadmap:

- **High (fixed):** `revoke` sends the token-authenticated control message
  while the grant is still live and awaits the listener ack before clearing
  the `0600` grant file; browser-level blocked egress reports
  `network_samples_blocked` with `truncated: true` instead of silent success.
- **Medium (fixed):** generation and absolute expiry are rechecked before
  response commit; process-group `SIGTERM`→`SIGKILL` with exit confirmation
  and exponential respawn backoff; `O_NOFOLLOW|O_CLOEXEC` plus `fstat`
  uid/mode/size grant checks; `vim.uv.hrtime()`-anchored absolute TTL ≤ 60 s;
  strict request key allowlists, invalid-token backoff, pre-concat size cap,
  in-flight idle timeout and a coarse playback prefilter covering `start()`
  and computed bracket forms.
- **Low (fixed):** strict loopback endpoint grammar, bounded Rust response
  line, required completeness flags, finite/bounded event fields, explicit
  grant-clear errors and `0700` directory enforcement.

**Residual risk:**

- Same-UID processes remain out of scope: they already control the editor
  session and helper stdio. Cross-user isolation and listener-side expiry
  still apply.
- The audit was internal to the two project workflows. An independent
  security re-review before enabling by default or releasing is recommended;
  the operator decision is tracked in R-139.
- The muted browser loads the operator page with `--mute-audio`,
  `autostart: false`, CSP and post-boot removal of audio globals, rather than
  a dedicated minimal HTML entrypoint. **The Strudel REPL compiles the
  request's `source` as arbitrary JavaScript**, so containment rests wholly on
  muted Chromium flag/env isolation, browser-level egress denial and process
  kill — not on a mini-notation-only input grammar. A minimal entrypoint
  decision is tracked in R-143 and requires a new ADR.
- Static URL detection is a coarse prefilter only; security relies on
  browser-level `route`/`routeWebSocket`, CSP, host-resolver rules and WebRTC
  policy enforcement.

**Verification recorded 2026-12-28:** `NO_COLOR=1 make verify` green on the
working tree; opt-in `make mcp-runtime-manual` passed 5/5 human cases
(R001–R005: baseline specs, default-off config, muted evaluation, explicit
failures, revocation stress), with verdicts in
`tests/fixtures/mcp-runtime-manual/results/`. The release candidate commit
gate is still pending commit/tag authorization.

## Independent security re-review (2026-12-28)

An independent read-only re-review of both this helper and the `strudel-mcp`
consumer found no confirmed token leak, audio bypass or external egress
bypass. It classified three findings as release blockers; all three are fixed:

- **F-1 (High, security record):** the residual-risk wording above was
  corrected — request source is arbitrary JavaScript evaluated by the Strudel
  REPL, so containment rests wholly on muted Chromium isolation, egress denial
  and process kill. The matching sentence in `strudel-mcp`
  `docs/development/RUNTIME_A1_PLAN.md` was corrected in commit `792ffeb`.
- **F-2 (Medium, false-success evaluation):** `evaluateMuted` now clears
  `window.__strdlPattern` before evaluation and checks `mirror.evaluate`'s
  `ok` flag; genuine evaluation failures return a structured
  `sandbox_failure` instead of `evaluated: true` with stale or empty events.
  Denied network sample-map loads (`error loading "<url>"`) are reported as
  `network_samples_blocked: true` with `truncated: true` and bounded partial
  events, as required by this ADR.
- **F-3 (Medium, listener cap bypass):** NDJSON framing state
  (`buffer`, `requests`, `inFlight`) now lives in the per-connection closure
  with a serialized async drain, so `maxRequestsPerConnection` cannot be
  reset by one line per TCP `data` event.

**Non-blocking follow-ups — fixed 2026-12-28 in this cycle:** F-4
(per-connection invalid-token backoff, removing the shared-loopback map); F-5
(platform-specific `O_CLOEXEC` in JS, macOS `NOFOLLOW_CLOEXEC` and `geteuid`
fd checks in `strudel-mcp`); F-6 (portable group detection via
`process.kill(-pid, 0)`, group liveness and unconditional `SIGKILL`); F-7
(skip listener revoke control after local TTL expiry); F-8 (flush revoke ack
and FIN before listener shutdown); F-9 (`:checkhealth strdl` reports the
muted endpoint, enable/granted/generation and `last_error`, never the token);
F-10 (monotonic listener deadline, grant unlink on shutdown, parent-death
watchdog); F-11 (cumulative in-page egress counter with delta attribution).

**Informational items closed 2026-12-28:** explicit CSP `object-src 'none'`,
`base-uri 'none'` and `frame-src 'none'` directives; removal of the
machine-specific default binary path in `scripts/mcp-runtime-query.mjs` in
favour of a portable sibling-checkout default with `STRDL_MCP_CONTEXT_SERVER`
override; and the matching
F-1 wording correction in `strudel-mcp/docs/development/RUNTIME_A1_PLAN.md`
(committed as `792ffeb` in that repository).

**Post-fix verification:** `NO_COLOR=1 make verify` green with new
deterministic specs for F-2, F-3 and blocked-load degradation; an opt-in
real muted-browser check returned `evaluated: true`, `audible: false`, two
events, `network_samples_blocked: true`, `truncated: true` and clean revoke.
The review was static inspection plus deterministic and opt-in smoke checks;
no active penetration testing was performed.

## Second independent review and F-A1/F-A2 fixes (2026-12-28)

A fresh read-only `security-auditor` pass confirmed no token leak, audio bypass
or external egress bypass and no High/Critical issue, and found two Medium
release-blocking issues, both now fixed:

- **F-A1 (Medium, listener rate cap):** `Date.now()` millisecond windows reset
  the documented 10/s and pre-auth 20/s caps every millisecond (~1000× bypass)
  and left synchronous `readGrant` disk I/O open to fresh loopback connections.
  Replaced with a single second-granularity `Math.floor(Date.now() / 1000)`
  budget of `CAPS.maxRequestsPerSecond` applied before `readGrant` for all
  requests. Deterministic spec: `second-granularity rate cap bounds
  unauthenticated requests`.
- **F-A2 (Medium, expired-grant lifecycle):** `M.grant()` did not revoke an
  expired grant before issuing a new one, so direct `:StrdlGrantMcpEval` after
  TTL hit `EADDRINUSE` on the stale listener and cleared the new grant file.
  `M.grant()` now calls `M.revoke()` when a prior token has expired; the
  listener also closes itself after flushing a `token_expired` response.
  Deterministic specs: `direct grant after TTL expiry rotates the stale
  listener` and `expired grant releases the listener port`.

**Related findings.** F-A3 (Rust default grant path missing the `nvim`
component) and the D-12 arbitrary-JS caveat were fixed in `strudel-mcp`
commit `792ffeb`. F-A4 (Chromium orphan on launch timeout and Lua SIGKILL stop
path) and F-A5 (remaining documentation drift) are recorded as lower-severity
follow-ups. H-1 (`speechSynthesis.speak` TTS audio path) is mitigated in
`MUTED_PAGE_INIT` by stubbing `speechSynthesis.speak` to count a blocked audio
attempt; H-2 (OS proxy / WebRTC-over-TCP egress) is mitigated by adding
`--no-proxy-server` to the strict launch allowlist alongside CSP,
route/WebSocket abort, host-resolver rules and WebRTC UDP policy. Specs cover
both; live TTS-audio and active proxy/WebRTC probing remains unverified.

**Verification:** `NO_COLOR=1 make verify` green on the working tree (8/8 Lua
muted-runtime specs, 461/461 helper checks, type check and health report).

## Independent re-review release blockers F-A1 and F-A2 (fixed 2026-12-28)

A follow-up read-only pass in `strudel-mcp`
`docs/development/RUNTIME_A1_PLAN.md` confirmed no High/Critical issue and
raised two Medium release-blocking findings in this helper. Both are fixed:

- **F-A1 (rate-window unit mismatch):** listener rate limiting now uses a
  second-granularity window (`Math.floor(Date.now() / 1000)`) against
  `CAPS.maxRequestsPerSecond` (10/s) before any `readGrant` disk I/O, so fresh
  connections cannot reset the cap or bypass it with unauthenticated traffic.
  Pinned by `second-granularity rate cap bounds unauthenticated requests` in
  `tests/helper/mcp-runtime.test.mjs`.
- **F-A2 (expired grant holds the listener port):** `readGrant` expiry marks
  `grantExpired`, `handle` returns `token_expired`, and the listener closes
  itself after flushing the response so `:StrdlGrantMcpEval` after TTL can
  rebind without `EADDRINUSE`. Pinned by
  `expired grant releases the listener port` in
  `tests/helper/mcp-runtime.test.mjs`.

**Verification:** `NO_COLOR=1 make verify` green (460 helper checks and 1212
correctness checks across 74/74 specs). Residual-risk acceptance with the
operator's name and date remains tracked in `strudel-mcp` R-16; same-UID
processes remain out of scope.
