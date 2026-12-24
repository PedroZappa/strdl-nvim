# ADR-0080: Readability scrim and high-contrast code profile over full-window visuals

- **Status:** Accepted
- **Date:** 2026-12-24
- **Relates to:** [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0060](0060-hydra-background-presentation.md),
  [ADR-0068](0068-full-window-draw-background.md)

## Context

ADR-0060 and ADR-0068 place Hydra and full-window draw frames with a negative
`zindex` (`-10` base, `-9` overlays) so Kitty draws them under terminal text.
That guarantees text is on top but gives no contrast guarantee: bright or busy
frames make Strudel/Hydra source hard to read. ADR-0060 recorded that Neovim
documents no opacity or editor-background facility, so a cell-background
`winhighlight` alone is not a reliable occluder of negative-z images.

## Decision

- Add `visual.background = { scrim = true, high_contrast = true }` under
  `config_version = 1`; both keys are booleans and session-settable.
- When a full-window background frame is rendered, `strdl.visual.native_img`
  places one window-sized translucent dark RGBA PNG (a bounded embedded 1x1
  `#0a0c12` at alpha 140, ~0.55, scaled by `vim.ui.img`) at `zindex = -1`,
  above the `-10`/`-9` visuals and below terminal text. It reuses `set(id,
  geometry)` on subsequent frames and deletes on `stop`, `pause`, `hush`,
  `panic`, `WinLeave`, `clear_all` and shutdown.
- While the scrim is active, `strdl.visual.scrim` saves and applies a
  window-local `winhighlight` profile that maps common syntax groups to bright
  high-contrast foregrounds (`StrdlVisualOnBg*`). The previous `winhighlight`
  is restored on clear.
- No managed window, text renderer, buffer mutation, alternate backend or new
  dependency is introduced; terminal alpha compositing is required for the
  scrim to dim the visuals.

## Consequences

- Source stays legible over arbitrary Hydra or full-window draw colours without
  changing the authored Strudel code.
- Placement count rises from one to two images per background frame (visual +
  static scrim); the scrim bytes are tiny and reused, so per-frame cost is one
  extra `set(id, geometry)`.
- Terminals that ignore alpha may not dim visuals sufficiently; disable the
  scrim with `visual.background.scrim = false` or use a terminal with Kitty
  graphics alpha support. No silent fallback to a window or text renderer is
  added (ADR-0060/0068).
- `tests/visual/scrim_spec.lua`, `tests/visual/native_img_spec.lua` and
  `tests/unit/config_spec.lua` cover the PNG, placement lifecycle,
  highlight restore and config validation.
