# ADR-0010: Auto-detect the in-Neovim image backend

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Neovim 0.13 includes an experimental `vim.ui.img` module that displays PNG
images through the Kitty graphics protocol. Neovim 0.11 and 0.12 have no native
image API; plugins such as `image.nvim` use the Kitty protocol or ueberzugpp.
Some terminals support no graphics protocol at all. The plugin must keep its
Neovim 0.11+ floor while still offering the best available visual path.

## Decision

- Default `visual.image.backend = 'auto'`.
- Detection order:
  1. `vim.ui.img` when available (Neovim 0.13+), using PNG bytes.
  2. An optional image plugin or ueberzugpp backend on Neovim 0.11/0.12.
  3. An ANSI/ASCII fallback (half-block/Braille characters with RGB highlights)
     in a dedicated terminal buffer.
- Explicit values (`vim.ui.img`, `image.nvim`, `ueberzugpp`, `ansi`, `ascii`, or
  `false`) override detection and must not silently fall back on a transient
  error.
- Backend selection is reported by `:checkhealth strdl`.
- Frame size, fps, target placement, and pause-when-hidden behavior are
  configurable.
- No Neovim image plugin is a hard dependency.

## Consequences

- Visuals work across a wide range of terminals without forcing a plugin
  install.
- The best path requires Neovim 0.13+ and a Kitty-protocol-capable terminal.
- Backend APIs can change; detection must be defensive and tested with stubs.
- ANSI/ASCII output is a degraded experience and cannot faithfully show Hydra
  shaders.

## Alternatives considered

- **Raise the floor to Neovim 0.13 and require `vim.ui.img` :** rejected because
  it excludes 0.11/0.12 users and non-Kitty terminals.
- **Require `image.nvim` :** rejected under the no-mandatory-plugin policy.
- **ANSI/ASCII only:** rejected because it discards available frame fidelity.

## Related decisions

- [ADR-0009](0009-in-neovim-visual-pipeline.md) — visual sources and native
  fallback.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — window
  lifecycle, visibility reporting, focus layout, and text alternatives.
- [ADR-0017](0017-linux-macos-first-release-platforms.md) — terminal matrix and
  Node 24 CI / Node 26 opt-in.
