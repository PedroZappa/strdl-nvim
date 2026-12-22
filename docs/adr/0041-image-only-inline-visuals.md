# ADR-0041: Image-only inline visuals

- **Status:** Accepted (2026-12-09); renderer choice superseded by
  [ADR-0044](0044-native-image-backend.md). Operator-confirmed permanent
  non-goal (2026-12-22, R-119): `vim.ui.img` only, no ASCII/text fallback or
  alternate graphics protocol. Phases are tracked in
  [`../IMAGE_ONLY_VISUAL_PLAN.md`](../archive/plans/IMAGE_ONLY_VISUAL_PLAN.md).
- **Date:** 2026-12-09
- **Decision needed:** whether to remove all text/ASCII pattern rendering and
  all managed visual windows, leaving only image.nvim-rendered inline visuals.

## Context

The plugin currently has three visual surfaces:

1. Native/ASCII text grids in buffers and virtual lines (`native.lua`,
   `animation.lua`, `inline.lua`, `summary.lua`, `accessibility.lua`).
2. Managed draw/hydra PNG windows via auto-detected backends including
   `ansi` /`ascii` (`backend.lua`, `visual.lua`, `state.lua`, `stream.lua`,
   `views.lua`).
3. Real `@strudel/draw` canvas frames rendered inline by image.nvim via
   `visual_image` events (`inline_image.lua`, `runtime.lua`,
   `runtime-helper/public/index.html`).

The user reports that the ASCII path is glitchy and misleading, and has
requested that it be removed entirely. When image.nvim cannot render, the user
wants an explicit notice and **no visual output**; audio remains available.

Accepted ADR-0009, 0010, 0033, 0034, 0035, 0036, and 0038 established the
native-first and fallback behavior. This ADR supersedes those visual decisions
only; it does not change audio consent, LSP, parser, or transport decisions.

## Decision

1. Remove every text/ASCII pattern renderer: `native.lua`, `animation.lua`,
   `inline.lua` rendering methods, `summary.lua`, and ASCII glyph/fallback logic
   in `accessibility.lua` and `backend.lua`.
2. Remove all managed visual windows and layouts (`float`, `split`, `buffer`,
   `focus`), the `draw` /`hydra` source registry for windows, `visual_frame`
   queueing, `views.lua`, window state, and the `ansi` /`ascii` backends.
   `:StrdlVisual` and related commands become compatibility no-ops that explain
   the new image-only model rather than opening windows.
3. Keep only the inline image path: evaluate a `.strudel` buffer, detect widget
   calls with `widgets.lua` for source rows, and render real canvas PNG frames
   through `image.nvim` using `inline_image.lua`.
4. Use the existing `native` helper stream strictly as an **event pump** for
   `pattern_events` /`visual_image`; no text is rendered from it. If changing
   the
   source name is needed later, it requires a separate protocol decision.
5. The hidden page stops emitting `visual_geometry` and stops recording fake
   canvas shapes. Painters are called directly on real offscreen canvases, and
   only local PNG paths cross `strdl/1` as `visual_image`.
6. If image.nvim is unavailable, unconfigured, or a render call fails, notify
   once per session and render nothing visual. Never reintroduce an ASCII or
   window fallback. Audio evaluation is unaffected.
7. Config is reduced to the image-only surface; native/view/accessibility
   glyph keys are removed or rejected. Historical ADRs remain immutable and are
   superseded by this record.

## Alternatives considered

- **Keep ASCII as fallback:** rejected — the user finds it glitchy and wants no
  visual rather than misleading text.
- **Keep managed draw/hydra windows:** rejected by explicit user scope choice.
- **Implement a native Kitty/Sixel backend in this plugin:** rejected — new
  protocol code, platform matrix, and duplicate of image.nvim's responsibility.
- **Use `vim.ui.img` :** unavailable on the installed Neovim 0.12.6 and deferred
  by ADR-0036.

## Consequences

- Large deletion across Lua, helper, tests, docs, and commands; existing
  acceptance records are superseded but preserved.
- Users without a working image.nvim backend get text notices and audio only.
- `strdl/1` stays versioned; removing additive events is allowed because this
  plugin is both producer and consumer, but older clients that expect
  `visual_geometry` will simply stop receiving it.
- Required gates must be rewritten around image-only behavior; the opt-in real
  hidden-engine check must still prove canvas PNG frames are produced.

## Acceptance criteria

- No Lua module writes pattern ASCII/virtual-line extmarks or opens a visual
  window; `:StrdlVisual*` commands no longer create UI.
- No helper event named `visual_geometry` is emitted; `geometry.mjs` and the
  fake 2D context are removed.
- A `.strudel` eval emits real canvas PNG paths and image.nvim places them
  inline under the source line; successful renders suppress all text.
- Missing/unusable image.nvim produces one notice and zero visual extmarks or
  image placements; audio evaluation still works.
- `NO_COLOR=1 make check`, `NO_COLOR=1 make verify`, and the opt-in real inline
  check pass; docs and changelog reflect the new model.

## Related decisions

- Supersedes visual parts of [ADR-0009](0009-in-neovim-visual-pipeline.md),
  [ADR-0010](0010-auto-detected-image-backend.md),
  [ADR-0033](0033-inline-visual-parity-contract.md),
  [ADR-0034](0034-scope-and-spectrum-inline-feasibility.md),
  [ADR-0035](0035-upstream-geometry-feed.md),
  [ADR-0036](0036-image-backed-inline-widgets.md), and
  [ADR-0038](0038-real-canvas-inline-frames.md).
- Keeps [ADR-0012](0012-explicit-autoplay-consent.md) (audio consent) and
  [ADR-0023](0023-opt-in-tooling-bootstrap.md) (no implicit install).
- [`../IMAGE_ONLY_VISUAL_PLAN.md`](../archive/plans/IMAGE_ONLY_VISUAL_PLAN.md) —
  phases.
