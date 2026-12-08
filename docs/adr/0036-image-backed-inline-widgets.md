# ADR-0036: Image-backed inline widgets (approved direction)

- **Status:** Accepted direction (2026-12-08). Implementation is gated by an
  explicit backend/dependency choice and a follow-up ADR amendment.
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
- **Still to decide before code:** concrete backend (`vim.ui.img` on Neovim
  0.13+, `image.nvim`, or another external protocol) and explicit dependency
  approval; DPI/geometry mapping; lifecycle and cleanup of image placements;
  licensing/compatibility verification. These belong in an amendment to this
  ADR and a new roadmap item (R-59).
- **Alternatives considered:** keep native text only (current baseline),
  force all users to install an image plugin (rejected: default must remain
  dependency-free), embed a browser window (rejected by ADR-0008/0033).
- **Consequences:** pixel parity becomes possible but only behind an opt-in
  gate; CI and required gates stay deterministic and backend-free; real
  validation remains opt-in with local hidden Chromium and vendored assets.
- **Related:** ADR-0008, ADR-0009, ADR-0033, ADR-0034, ADR-0035, `ROADMAP.md`
  R-59, `INLINE_LOOK_PARITY_PLAN.md`.
