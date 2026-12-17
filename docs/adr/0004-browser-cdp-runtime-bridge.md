# ADR-0004: Attach to a browser Strudel session via CDP

- **Status:** Superseded by [ADR-0008](0008-hidden-headless-engine.md)
- **Date:** 2026-11-29

## Context

Strudel core has no documented general HTTP/WebSocket evaluation endpoint.
`@strudel/websocket` is pattern input only. The web REPL evaluates a whole
JavaScript document through `window.strudelMirror.repl.evaluate(...)`, and the
page exposes `window.strudelMirror`. The existing `gruvw/strudel.nvim`
demonstrates browser automation with Puppeteer/CDP.

## Original decision

The first runtime provider attached to an existing Strudel page through a local
Node/CDP helper, with optional plugin-managed browser launch.

## Why superseded

The product goal changed: the performer should not need to open, focus, or
manage a browser window. A hidden, plugin-owned engine satisfies that goal while
preserving Web Audio, `@strudel/draw`, and Hydra. Attaching to a user-visible
page is now advanced/deferred prior art rather than the default architecture.

## Retained lessons

- Evaluate through Strudel's transpiler path, never raw `Function()`.
- Capture errors from `repl.state.evalError` and logs from the `strudel.log` DOM
  event.
- Ask before using any autoplay user-gesture workaround.
- Keep `custom` and `noop` providers as extension/degraded modes.

## Alternatives considered at the time

- Assume a WebSocket evaluate endpoint: rejected because none is documented.
- Embed `@strudel/repl` or `@strudel/embed` in a plugin-owned page: now adopted
  in a headless form by ADR-0008.
- Ship runtime features later: rejected; live evaluation is core to the product.
