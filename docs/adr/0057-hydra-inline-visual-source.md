# ADR-0057: Hydra inline visual source

- **Status:** Accepted (2026-12-18). Authorizes the R-108 proof of concept and
  R-95 implementation, subject to the remaining R-108 exit criteria.
- **Date:** 2026-12-18
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md) (hidden headless
  engine), [ADR-0021](0021-hydra-local-assets.md) (local Hydra assets),
  [ADR-0041](0041-image-only-inline-visuals.md) (image-only boundary),
  [ADR-0044](0044-native-image-backend.md) (`vim.ui.img` renderer),
  [ADR-0024](0024-v1-api-stability.md) (stable surface),
  [`VISUAL_ENGINE_PHASE0.md`](../archive/plans/VISUAL_ENGINE_PHASE0.md),
  [`ROADMAP.md`](../ROADMAP.md) R-95.

## Context

Hydra already runs in the hidden Chromium helper with locally vendored
`@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` (ADR-0021). The hidden page
exposes `initHydra`, `clearHydra` and `H`, tags the WebGL canvas
`data-strdl-source=hydra` / `data-strdl-view=hydra`, and the opt-in
`make real-engine-hydra` check captures a real PNG inside the helper.

ADR-0041 removed the `hydra` visual stream and all managed windows, leaving
only inline `@strudel/draw` frames. R-95 records the open request for a real
Hydra visual surface in Neovim and states that reopening it requires a new ADR:
the reversal must be recorded here, not by rewriting a completed ADR.

Upstream research confirms Hydra is browser-bound and WebGL-based, has no
supported headless Node mode, and needs capture inside its render loop. There
is no official Hydra-sanctioned Playwright or Puppeteer workflow. The existing
hidden Chromium helper is therefore the only runtime with evidence behind it.

## Decision

- Reopen an opt-in `hydra` visual source. It captures the tagged Hydra WebGL
  canvas as bounded PNG frames and presents them inline through `vim.ui.img`.
  ADR-0041's no-Hydra-stream clause is superseded **only** for this source;
  its no-window, no-text-fallback contract remains in force.
- Use the existing hidden Chromium helper and the existing `strdl/1`
  JSON-lines protocol. Add no second `visual-runtime/` npm package, no new
  browser process per update, no new external dependency, and no protocol
  version bump. The helper already owns runtime lifecycle, vendored assets and
  cleanup (ADR-0006, ADR-0008, ADR-0021, ADR-0023).
- Treat Hydra source as editor-authored code with the same trust level as
  evaluated Strudel code. Never fetch Hydra source from a network at capture
  time; the vendored assets are the only allowed source.
- Reuse the bounded `visual_image` event shape (local PNG path, dimensions,
  `seq`, `widget_key`, `source`) and extend only its source tag to `hydra`.
  WebGL-unavailable and terminal-unsupported errors are explicit, non-modal
  and never fall back to text.
- Keep the source off by default under the existing `visual.enable` gate.
  Capture only while the source is active and a consumer is attached.
- Record the real capture path in the opt-in `make real-engine-hydra` check;
  never add real WebGL or a visible browser to `make check`, `make verify`,
  `setup()` or CI.

## Rationale

The missing capability is one hop, not a new subsystem: Hydra already renders
in the helper, and the helper already knows how to bound and emit canvas PNGs.
Reusing those boundaries keeps the change auditable, preserves the optional
runtime, and avoids duplicating Chromium lifecycle and pinned vendored assets.
Accepting the source explicitly rather than silently changing ADR-0041 keeps
the decision record truthful and satisfies R-95's exit criterion.

## Alternatives

- **Separate `visual-runtime/` package with its own IPC** — rejected: no
  measured benefit, duplicates packaging, dependency pins and cleanup, and
  contradicts ADR-0023's opt-in tooling boundary.
- **Native WebGL/GPU rendering inside Neovim** — rejected: no such API exists
  in the target release, and it would require reimplementing Hydra.
- **Visible browser window or persistent user-facing Chromium profile** —
  rejected by ADR-0008; the runtime stays hidden and headless.
- **Managed visual window, floating panel or text renderer** — rejected by
  ADR-0041/0044; the presentation stays image-only and inline.
- **Headless-gl / Node-only Hydra** — rejected: upstream support is unfinished
  (issue #121) and would fork or replace the engine.

## Consequences

- R-108 and R-95 are unblocked by this decision; R-108's proof of concept and
  baseline still gate R-95 implementation.
- The helper needs source-tagged capture and an explicit WebGL error path.
- Docs must state that Hydra frames are inline images, not a visual window,
  and that capture is opt-in.
- A new `hydra` source increases the surface described by `PLUGIN_SKELETON.md`,
  `USER_MANUAL.md`, `COMMANDS.md` and `doc/strdl.txt`; ADR-0024 classification
  happens before any config or command addition (see ADR-0059).

## Verification

Acceptance requires: the ADR status becomes Accepted by operator decision;
R-108's proof of concept emits a real bounded Hydra `visual_image` event from
the existing helper; deterministic fakes cover the event and error paths; and
`NO_COLOR=1 make verify` stays green with no new required dependency.
