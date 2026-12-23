# ADR-0008: Run Strudel in a hidden headless engine

- **Status:** Accepted; transport wording reconciled with pipe-based
  implementation on 2026-12-23 (R-128).
- **Date:** 2026-11-29
- **Supersedes:** [ADR-0004](0004-browser-cdp-runtime-bridge.md)

## Context

The user wants the plugin to run everything inside Neovim without requiring a
visible browser. Strudel's pattern core can run in Node, but Web Audio
(`superdough`), `@strudel/draw`, and Hydra/WebGL are browser APIs. Strudel's own
"headless-repl" example still runs in a browser page served by Vite; it only
hides the UI. `@strudel/osc` and `@strudel/midi` can drive external synths
without a browser, but they cannot reproduce Web Audio samples or Hydra visuals.

The user chose a hidden headless engine: no visible browser window, but a
plugin-owned headless Chromium process may run as a local sidecar.

## Decision

- Default provider is `headless`; `custom` and `noop` remain supported.
- A local Node helper launches Chromium headlessly via Playwright pipe
  transport (no TCP CDP debugging port) and loads a bundled Strudel page based
  on `@strudel/web` (or `@strudel/repl`). No public website is required by
  default.
- Web Audio via `superdough` runs inside the hidden page. Evaluation goes
  through Strudel's transpiler path, never raw `Function()`.
- `@strudel/draw` and Hydra are available in the same hidden page for frame
  capture.
- Explicit consent is still required before any autoplay gesture workaround.
  The default is no simulated gesture; see
  [ADR-0012](0012-explicit-autoplay-consent.md).
- A visible debug mode and a browser-attach provider are deferred, not part of
  first release.
- Helpers and browser failures must never break editing, Tree-sitter, or LSP.

## Consequences

- The performer no longer opens, focuses, or manages a browser window.
- Chromium remains a process/runtime dependency for audio, draw, and Hydra.
- Runtime integration still depends on page internals such as
  `window.strudelMirror`; version pins and health checks are required.
- The helper protocol must carry control messages, logs, errors, frames, and
  pattern events.
- CI needs a fake engine; real-browser checks are opt-in.

## Alternatives considered

- **No Chromium at all, Node + OSC/MIDI:** rejected because Web Audio samples
  and Hydra would be unavailable.
- **Pure Lua/Neovim engine:** rejected as a reimplementation of the Strudel
  compiler, scheduler, and audio stack.
- **Visible browser attach:** superseded; kept only as deferred prior art.

## Related decisions

- [ADR-0012](0012-explicit-autoplay-consent.md) — per-session grant.
- [ADR-0013](0013-versioned-helper-protocol.md) — protocol/version handshake.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — owned processes and
  cleanup.
- [ADR-0019](0019-capture-export-and-external-io.md) — export and external I/O.
