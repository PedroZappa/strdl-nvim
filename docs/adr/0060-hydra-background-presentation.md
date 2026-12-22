# ADR-0060: Opt-in Hydra full-window background presentation

- **Status:** Accepted (2026-12-21). Authorizes the R-95 background work; the
  human-visible result still requires an operator verdict in a real terminal.
- **Date:** 2026-12-21
- **Relates to:** [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0044](0044-native-image-backend.md),
  [ADR-0057](0057-hydra-inline-visual-source.md),
  [ADR-0058](0058-visual-frame-transport-and-image-lifecycle.md),
  [ADR-0059](0059-visual-config-and-command-surface.md),
  [ADR-0024](0024-v1-api-stability.md),
  [`VISUAL_ENGINE_PHASE0.md`](../archive/plans/VISUAL_ENGINE_PHASE0.md),
  [`ROADMAP.md`](../ROADMAP.md) R-95.

## Context

An operator asked for Hydra visuals to fill the whole Neovim buffer background
instead of appearing as small inline frames under a source line. The current
contract is image-only and inline: ADR-0041 removed managed windows, layouts
and layers, and ADR-0044 fixed the renderer to `vim.ui.img`. ADR-0057 reopened
Hydra as an opt-in inline source and explicitly retained the no-window and
no-text-fallback boundary.

Phase 0 research verified that `vim.ui.img` places images by screen-cell
coordinates with a `zindex`. Kitty documents negative z-index as "drawn under
the text", but Neovim does not document that behavior and upstream maintainers
flagged the semantics as unsettled for 0.13.1. There is no documented opacity
or editor-background facility. A full-window image is therefore a new
presentation mode, not a reconfiguration of the existing inline path.

## Decision

- Add an opt-in `background` presentation mode for the `hydra` visual source.
  It places a window-sized `visual_image` behind buffer text using a negative
  `zindex`, with no buffer-text mutation, no virtual-row reservation, no
  managed window, no text fallback and no alternate backend.
- The backend remains `vim.ui.img` only. No new dependency, package boundary,
  config key, `config_version` change, protocol version or pixel bytes in
  `strdl/1` are introduced. The existing bounded local PNG path and frame
  lifecycle from ADR-0058 remain in force.
- Inline presentation stays the default. The background mode is off until a
  person selects it for the `hydra` source, and it is gated by the existing
  `visual.enable` and image-backend settings.
- A failed placement, an unavailable backend or an unusable terminal is an
  explicit non-modal diagnostic; it never falls back to a window, text renderer
  or a different backend. Audio evaluation is unaffected.
- ADR-0041's no-background clause is superseded **only** for this opt-in Hydra
  mode. Its no-window, no-text-fallback contract and ADR-0044's single-backend
  decision remain in force. No completed ADR is rewritten.

### ADR-0024 classification

- The `hydra` source name and `strdl://visual/hydra` URI remain stable.
- The new `background` presentation selector is **stable when opted into**:
  its default (off), opt-in gate and error behavior are contractual; its
  implementation details, including the exact negative z-index value, are
  experimental and may change with a changelog note.
- No stable config key or top-level command name changes. Source selection is
  classified as an additive extension of the existing `visual.*` surface and
  the `:StrdlVisual` argument path, not a `visuals.*` namespace.

## Rationale

The helper already produces real, bounded Hydra PNGs and `vim.ui.img` already
accepts window-relative geometry. Adding a presentation branch is a smaller and
more auditable change than a managed window or a new backend. Keeping it opt-in
preserves the locked inline default while letting an operator decide whether
the experimental negative-z path works on their terminal.

## Alternatives

- **Viewport-wide inline frame behind the source line** — rejected: it does
  not produce a whole-buffer background and would not answer the request.
- **Managed float/split window with an image** — rejected by ADR-0041/0044;
  needs a much broader contract reversal and layout management.
- **Alternate backend or terminal background protocol** — rejected by
  ADR-0044; adds dependency and platform scope without evidence.
- **Make background the default for Hydra** — rejected: the z-index behavior is
  undocumented upstream, so a silent default would risk broken visuals.

## Consequences

- R-95 gains a new exit criterion and a new opt-in operator case; R-108 stays
  archived and is not reopened.
- Headless tests can cover geometry and lifecycle with a fake `vim.ui.img`;
  actual under-text rendering needs a real terminal verdict and is never a
  required gate.
- Resize, scroll and tmux passthrough behavior must be handled by the existing
  placement refresh path; upstream redraw loss (issue #43268) stays a known
  limitation.
