# ADR-0076: Opt-in bounded `websocket(url)` parity

- **Status:** Accepted (amends ADR-0026 network boundary)
- **Date:** 2026-12-24
- **Relates to:** [ADR-0026](0026-privacy-and-security-boundaries.md),
  [ADR-0031](0031-network-sample-maps.md), [ROADMAP R-135](../ROADMAP.md)

## Context

`@strudel/websocket@1.4.0` provides `websocket(addr)`, which opens a WebSocket
to `addr`, parses incoming messages as JSON and returns a Strudel signal with
the latest value. Upstream has no scheme validation, no message or connection
bounds, no reconnect limit and no close path on stop/hush. ADR-0026 restricted
outbound network access to bootstrap and seven disclosed sample-map URLs.

The operator chose **full upstream address freedom with added security
precautions** rather than loopback-only restriction or blanket exclusion.

## Decision

- **`runtime.network.websocket = false` by default** (boolean-validated in
  `lua/strdl/config.lua`, forwarded through `engine_config()` and `?websocket=1`
  to the hidden page). When disabled, calling `websocket(...)` fails loudly
  with a clear `ADR-0076` policy error instead of the upstream `[mini] parse
  error`; no socket is opened.
- When enabled, `runtime-helper/public/websocket-bridge.mjs` exposes
  upstream-compatible `websocket(addr)` on `globalThis` and `web.strudelScope`:
  - arbitrary `ws:` / `wss:` hosts are allowed (full parity), while other
    schemes, credentials, fragments, empty hosts and addresses over 512 chars
    are rejected;
  - at most 8 distinct connections, 64 KiB per JSON message, 5 reconnect
    attempts per address, and bounded `websocket_event` lifecycle logs (no
    composition text, payload contents or URL query strings); intentional
    teardown suppresses reconnect and extracted addresses are normalized before
    reuse checks;
  - sockets are closed on `stop`, `hush` and re-evaluation when their address
    is no longer referenced in the new buffer, improving on upstream's
    unclosed connections;
  - URL strings must be **single-quoted** (or use `// mini-off`), because
    upstream's transpiler treats double-quoted strings as mini-notation.
- Include an opt-in `websocket` entry in the offline reference dataset
  (`scripts/build-reference.mjs`) documenting the toggle, syntax and bounds.

## Consequences

- Full upstream live external data functionality is available when the
  operator explicitly enables it; default sessions remain unchanged and
  no-telemetry.
- No new dependencies: the bridge is pure JS, and `make real-websocket-bridge`
  uses a temporary dependency-free RFC6455 loopback server for real evidence.
- Enabling the toggle permits arbitrary outbound `ws:`/`wss:` connections
  initiated by evaluated pattern code; operators should treat enabled
  sessions accordingly.

## Validation

- `tests/helper/websocket-bridge.test.mjs` (5 cases), config and browser URL
  specs, hidden-page wiring assertions, `NO_COLOR=1 make verify` full gate.
- Opt-in `make real-websocket-bridge` exercises a real hidden Chromium socket
  against a temporary loopback server and verifies teardown on `:StrdlStop`.
