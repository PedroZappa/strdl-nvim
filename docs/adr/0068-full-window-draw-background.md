# ADR-0068: Full-window background presentation for underscoreless draw methods

- **Status:** Accepted (2026-12-22) by explicit operator request.
- **Date:** 2026-12-22
- **Relates to:** [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0044](0044-native-image-backend.md),
  [ADR-0057](0057-hydra-inline-visual-source.md),
  [ADR-0060](0060-hydra-background-presentation.md),
  [ADR-0066](0066-refresh-strudel-runtime-pins.md).

## Context

In the pinned Strudel 1.4.0 REPL, underscore-prefixed methods (`_pianoroll`,
`_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, and the plugin's
`_animate`) place inline widgets under the evaluated code line, while the
underscoreless methods (`pianoroll`, `punchcard`, `wordfall`, `spiral`,
`pitchwheel`, `scope`/`tscope`, `fscope`, `spectrum`, `animate`) paint a
whole-window `#test-canvas` with their own `requestAnimationFrame` loop. The
operator asked for those full-window methods to render inside Neovim like the
REPL, and for Hydra's full-window background presentation to keep working.

ADR-0041 removed managed windows and text renderers; ADR-0044 fixed the backend
to `vim.ui.img`; ADR-0060 superseded ADR-0041's no-background clause **only**
for the opt-in Hydra background using window-sized `vim.ui.img` placement with
negative `zindex` (`lua/strdl/visual/native_img.lua` `background_placement`).

## Decision

- Extend ADR-0060's full-window background presentation to the ten
  underscoreless `@strudel/draw` / analyser canvas methods (including the
  `tscope` alias for `scope`). Underscore-prefixed methods keep their
  inline-under-code-line placement.
- Detection and evaluation stay in the hidden page: `full-window-options.mjs`
  detects underscoreless calls outside comments/strings, strips those calls
  from the code sent to `repl.evaluate` (they return `this` upstream, so
  stripping preserves composition), and paints the matching pinned painter on
  a bounded hidden offscreen canvas driven by the helper's existing pattern
  poll. Upstream's own `#test-canvas` / rAF loops are therefore never started
  in the hidden DOM.
- Frames are emitted as additive `visual_image` events with optional
  `presentation = 'background'` and `widget_key = '<method>:background'`.
  `lua/strdl/visual/runtime.lua` routes them through `native_img.render` with
  the same `background_placement` used by Hydra; no new command, config key,
  `config_version` change or `strdl/1` protocol-version bump is introduced.
- The backend remains `vim.ui.img` only (Neovim 0.13+, Kitty protocol). No
  managed window, no text fallback, no alternate backend, no new dependency,
  and no pixel bytes over `strdl/1`. Bounds from ADR-0058 remain: <= 1024 px
  per side, <= 1 MiB PNG, <= 60 fps per key, <= 32 keys, and bounded temp
  files cleaned on replacement/teardown.
- Teardown on stop, pause, hush, disconnect, quit, `VimLeavePre`, and
  re-evaluation without full-window calls clears both the hidden canvas and
  the Neovim image placements.
- `print()` / `_print()` are DOM/text outputs and stay excluded (ADR-0039 /
  ADR-0041).

## Known deviations (documented, not silent)

- `spectrum()` uses the pinned `paintSpectrum` fscope-style bars instead of
  upstream's scrolling `getImageData` waterfall; stateful pixel-history
  scrolling is outside the bounded fresh-canvas frame pipeline.
- `scope()` / `fscope()` use the bounded analyser (`__strdlAnalyzer`, <= 64
  samples) and `paintScope` / `paintSpectrum` with inline-style defaults rather
  than upstream's full-resolution analyser arrays and `pos=0.75`/`scale=0.25`
  defaults.
- Whole-window canvases are bounded to <= 1024 px per side rather than native
  DPR-scaled browser window dimensions; `vim.ui.img` scales the PNG to the
  window's screen cells.

## Consequences

ADR-0041's no-background clause is superseded **only** for these opt-in
underscoreless draw methods and the Hydra background (ADR-0060). All other
no-window, no-text-fallback and single-backend constraints remain in force.
An opt-in human wizard (`make full-window-wizard`) covers the real-terminal
presentation boundary; the deterministic gate verifies detection, stripping,
frame routing, bounds and teardown. Screen-absolute background placements are
cleared on `WinLeave` as well as on stop/hush/panic, so moving focus to the
sidebar or another split does not leave stale or doubled frames behind.
