# ADR-0036: Image-backed inline widgets (approved direction)

- **Status:** Accepted (2026-12-08). Backend decision: `image.nvim`, which is
  already present locally. `vim.ui.img` is deferred until Neovim 0.13+ is a
  stable release. The backend remains opt-in (`visual.inline.image_backend`).
  Partially superseded by [ADR-0038](0038-real-canvas-inline-frames.md)
  (accepted 2026-12-09): the geometry-only / no-canvas-capture constraint is
  relaxed for a real-canvas inline path. **Amended 2026-12-09:** the backend is
  now enabled by default when `image.nvim` is available; native text remains the
  fallback. The plugin still installs nothing.
- **Date:** 2026-12-08
- **Context:** ADR-0033 and ADR-0034 established native text as the inline
  baseline and accepted coarse analyser text for `_scope` / `_spectrum`.
  ADR-0035 made upstream geometry authoritative for the six graphics widgets.
  Canvas/WebGL pixel fidelity remains the largest remaining gap to the pinned
  Strudel REPL: the REPL draws canvases (500×60, 275×275, 200×200) as CodeMirror
  block widgets, while Neovim virtual lines cannot host pixels. The user has
  approved pursuing image-backed inline widgets.
- **Decision (direction):** allow opt-in pixel rendering of inline widget
  geometry inside Neovim, without a visible browser window, without network
  access, and without changing the default native-text path. The implementation
  must reuse ADR-0035 `visual_geometry` / analyser data rather than capture
  arbitrary DOM canvases, must remain bounded (size, count, fps), must respect
  `reduce_motion` and `no_color`, and must work with no backend installed
  (native text fallback).
- **Backend decision (2026-12-08):** use `image.nvim` via `api.from_file` with
  `inline = true`, bound to the source buffer/window. The hidden page renders
  the ADR-0035 geometry onto an offscreen canvas and the helper writes a bounded
  PNG into the OS temp directory, emitting only the local path as
  `visual_image`;
  no pixel bytes enter `strdl/1` and no DOM widget canvas is captured.
  `vim.ui.img`
  is deferred until Neovim 0.13+ is stable. DPI/geometry mapping and plugin
  compatibility are covered by the R-59 implementation and its opt-in check.
- **Alternatives considered:** keep native text only (current baseline),
  force all users to install an image plugin (rejected: default must remain
  dependency-free), embed a browser window (rejected by ADR-0008/0033).
- **Consequences:** pixel parity becomes possible but only behind an opt-in
  gate; CI and required gates stay deterministic and backend-free; real
  validation remains opt-in with local hidden Chromium and vendored assets.
- **Related:** ADR-0008, ADR-0009, ADR-0033, ADR-0034, ADR-0035, ADR-0038,
  `ROADMAP.md` R-59, `INLINE_LOOK_PARITY_PLAN.md`.

## Amendment (2026-12-09): draw pixels by default, ASCII only as fallback

The user requested that `@strudel/draw` visuals be inline by default rather than
in managed float windows, with native ASCII used only when pixels are
unavailable. The earlier "default must remain dependency-free" concern is met by
fallback rather than by disabling pixels: `visual.inline.image_backend` defaults
to `'image.nvim'`; if the module is absent, or the user sets it to `false`, or
`reduce_motion` /`no_color` is active, native text renders instead. No plugin or
system dependency is installed by `setup()`.

A rendered pixel frame now suppresses the quantized ASCII frame for that widget
only, so the previous glitchy text/image overlay is eliminated. Other widgets
continue to use native text until their own pixel frames arrive. Managed float
or split windows remain explicitly opt-in via `:StrdlVisual draw <layout>` and
are never used by evaluation-driven inline visuals.
