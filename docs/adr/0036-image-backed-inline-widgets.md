# ADR-0036: Image-backed inline widgets (approved direction)

- **Status:** Accepted (2026-12-08). Backend decision: `image.nvim`, which is
  already present locally. `vim.ui.img` is deferred until Neovim 0.13+ is a
  stable release. The backend remains opt-in (`visual.inline.image_backend`).
  Partially superseded by [ADR-0038](0038-real-canvas-inline-frames.md)
  (proposed 2026-12-09): the geometry-only / no-canvas-capture constraint is
  relaxed for an opt-in real-canvas inline path; the `image.nvim` backend
  decision is unchanged.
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
  PNG into the OS temp directory, emitting only the local path as `visual_image`;
  no pixel bytes enter `strdl/1` and no DOM widget canvas is captured. `vim.ui.img`
  is deferred until Neovim 0.13+ is stable. DPI/geometry mapping and plugin
  compatibility are covered by the R-59 implementation and its opt-in check.
- **Alternatives considered:** keep native text only (current baseline),
  force all users to install an image plugin (rejected: default must remain
  dependency-free), embed a browser window (rejected by ADR-0008/0033).
- **Consequences:** pixel parity becomes possible but only behind an opt-in
  gate; CI and required gates stay deterministic and backend-free; real
  validation remains opt-in with local hidden Chromium and vendored assets.
- **Related:** ADR-0008, ADR-0009, ADR-0033, ADR-0034, ADR-0035, `ROADMAP.md`
  R-59, `INLINE_LOOK_PARITY_PLAN.md`.
