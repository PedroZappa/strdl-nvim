# ADR-0058: Visual frame transport and image lifecycle

- **Status:** Accepted (2026-12-18).
- **Date:** 2026-12-18
- **Relates to:** [ADR-0013](0013-versioned-helper-protocol.md) (versioned
  helper protocol), [ADR-0038](0038-real-canvas-inline-frames.md) (real canvas
  frames), [ADR-0044](0044-native-image-backend.md) (`vim.ui.img`),
  [ADR-0028](0028-visual-performance-and-export-decisions.md) (performance),
  [ADR-0057](0057-hydra-inline-visual-source.md),
  [`VISUAL_ENGINE_PHASE0.md`](../archive/plans/VISUAL_ENGINE_PHASE0.md).

## Context

The helper already writes bounded PNG frames to a local temporary file and
emits `visual_image` with a path, dimensions, `seq`, key and source. Neovim's
0.13 `vim.ui.img` accepts only PNG bytes and places them at screen-cell
coordinates; `set(id, opts)` re-places an existing image but cannot replace its
pixels. The installed backend already handles this by creating a new image and
deleting the previous one whenever bytes change.

ADR-0028 forbids changing the default fps without real terminal measurements.
No benchmark exists at the time of this decision, and no consumer-driven
backpressure channel exists yet.

## Decision

- Keep local bounded PNG files and a path in `strdl/1`. No pixel bytes enter
  the protocol, and no protocol version changes.
- Keep the existing frame bounds, per-widget rate limit, monotonic `seq` and
  stale-frame dropping. Extend the Lua side to reject frames with `seq` older
  than the last rendered frame instead of relying only on helper-side flush.
- Keep the image lifecycle rule already implemented in
  `lua/strdl/visual/native_img.lua`: reposition via `set(id, opts)` only when
  bytes are unchanged; otherwise `set(bytes, opts)` then `del(previous)`.
- Do not add a Unix domain socket, named pipe, shared-memory channel or atomic
  temporary-file replacement scheme unless a recorded benchmark shows the
  current path is the bottleneck. Do not promise 30/60 fps PNG transport.
- Keep the current fps defaults (`visual.image.fps = 12`, helper
  `DEFAULT_CONFIG.fps = 12`). A 10 FPS default is a target only after real
  Ghostty/Kitty and tmux measurements; ADR-0028 remains in force.
- Keep the fixed `zindex = 10`. No public opacity, layering or `resolution`
  option is added; Kitty's under-text negative z-index is undocumented in
  Neovim and unsettled upstream (issue #43134).
- Keep image cleanup on `VimLeavePre`, stop, disconnect and buffer/window
  closure. Treat upstream issue #43268 (images lost on redraw/resize) as a
  known limitation to document and probe, not as a reason to change transport.

## Rationale

The current transport is local, auditable, bounded, already tested, and needs
no new dependency. It also matches ADR-0013/0038: only paths and metadata cross
the protocol. The `vim.ui.img` update limitation is a property of the installed
API, not of our backend; encoding it as an ADR prevents future work from
assuming in-place pixel replacement is possible.

## Alternatives

- **Unix socket or named pipe IPC** — deferred: adds lifecycle and backpressure
  complexity with no measurement showing a benefit.
- **Shared memory** — deferred: platform-specific, no evidence it is needed
  at the bounded frame sizes in use.
- **Atomic temporary-file replacement** — rejected for now: `visual_image`
  paths are immutable per frame and the helper already bounds and validates
  them.
- **Consumer-driven backpressure protocol** — deferred until the Lua side can
  demonstrate dropped work; helper-side rate limiting is current policy.
- **Unmeasured 10 FPS or 30/60 FPS defaults** — rejected by ADR-0028.

## Consequences

- R-108 must measure generation, PNG encoding, transport, image update and
  editor responsiveness before any fps or transport change is proposed.
- The Hydra inline source (ADR-0057) reuses this contract unchanged.
- No new config key or protocol version is introduced by this decision.
- Unknown images after `CTRL-L` /resize remain a documented upstream limitation.

## Verification

Acceptance requires: a deterministic test that an older `seq` is ignored by
the Lua renderer; a test that unchanged bytes only re-place an image while
changed bytes create and delete; the existing helper bounds unchanged; and
recorded benchmark results in `docs/TEST_PLAN.md` before any default change.
