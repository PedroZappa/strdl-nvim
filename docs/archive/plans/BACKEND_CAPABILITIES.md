# Backend capability investigation (R-71)


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** roadmap item [`R-71`](../../ROADMAP.md); architecture
[ADR-0042](../../adr/0042-layered-visualization-engine.md). This document
records
historical R-71 findings about the retired `image.nvim` backend;
[ADR-0044](../../adr/0044-native-image-backend.md)
supersedes that renderer choice with `vim.ui.img`. The renderer-free capability
module remains advisory and does not authorize a dependency or graphics
protocol.

## Verified facts

- The installed image.nvim exposes three backends: `kitty`, `sixel`, and
  `ueberzug`. Its `kitty_method` option is `normal` (default) or
  `unicode-placeholders` (`share/lua/5.1/image/init.lua`).
- image.nvim does **not** auto-detect the terminal. The backend and
  `kitty_method` are selected by user configuration. Detection in this plugin is
  therefore advisory only.
- In `unicode-placeholders` mode the kitty backend transmits a virtual
  placeholder and writes placeholder cells; it needs an explicit configuration
  choice (in this project, Ghostty+tmux uses
  `kitty_method = "unicode-placeholders"`).
- The sixel backend encodes images through ImageMagick and warns that tmux
  passthrough may not be enabled. It is not usable without that external tool.
- image.nvim checks tmux passthrough with `tmux show -Apv allow-passthrough`.
  This plugin deliberately does **not** run that external command: gating checks
  must stay local and deterministic, so passthrough is reported as unknown.
- Common environment hints: `KITTY_WINDOW_ID` /`KITTY_PID` or `TERM` containing
  `kitty`; `TERM_PROGRAM=Ghostty` /`WezTerm` (kitty protocol); `TERM` containing
  `sixel` or `TERM_PROGRAM=foot` /`mlterm`; `ITERM_SESSION_ID` (iTerm2 inline
  images); `TMUX` (multiplexer present).

## Implemented

`lua/strdl/visualization/backends/capabilities.lua` exposes `detect(opts)` and
`select(opts, capabilities)`:

- `detect` reads an injectable environment table and reports `kitty`, `sixel`,
  `iterm2`, `tmux`, `tmux_passthrough = nil`, `unicode_placeholders`, and the
  configured `kitty_method`. Hints are never treated as guaranteed support.
- `select` preserves the configured backend and method. It returns
  `noop` only when visuals are explicitly disabled or the image API is
  unavailable. No hint silently switches backends or changes `kitty_method`.

This is renderer-free and adds no dependency, no terminal escape sequence, no
ImageMagick call, and no change to the existing "one notice, no visual"
behavior.

## Explicitly not done

- No Kitty graphics protocol or Sixel encoder was implemented.
- No backend was installed, downloaded, or made mandatory.
- No canvas backend or optional dependency was introduced.
- No automatic switch between kitty/sixel/iterm2 was added.

Implementing a protocol encoder or introducing a dependency requires a separate,
explicit approval and an ADR before any code change.
