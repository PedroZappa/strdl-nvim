# ADR-0017: Linux/macOS first-release platforms

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The helper spawns Node and a hidden Chromium process and relies on terminal
graphics capabilities that differ across platforms. Supporting every platform
at launch would dilute first-release verification. CI also needs one stable
Node line with a controlled opt-in for the next line.

## Decision

- Linux and macOS are required for the first release.
- Windows is planned later as best-effort support; no first-release promise
  is made for it.
- The planned terminal matrix covers Kitty/vim.ui.img on Neovim 0.13+,
  image.nvim or ueberzugpp on 0.11/0.12, ANSI truecolor fallback, and a
  no-image native `steps` view.
- Required CI targets Node 24; Node 26 is opt-in.
- Helper, Chromium, and project paths are resolved from configuration and
  runtime discovery, not machine-specific hardcoded locations.

## Consequences

- CI can gate on a smaller, reproducible Linux/macOS matrix.
- Windows-specific failures are accepted as best-effort until a later ADR.
- Health output is planned to report platform and terminal capability gaps
  instead of failing silently.
- Documentation must not imply guaranteed Hydra or image support on every
  terminal.

## Alternatives considered

- Full Windows support at launch: deferred to keep verification focused.
- macOS-only release: rejected because Linux CI and users are part of the
  first-release target.
- Test every Node release: rejected as unnecessary CI cost.

## Related decisions

- [ADR-0002](0002-neovim-011-and-builtin-lsp.md) — Neovim floor.
- [ADR-0010](0010-auto-detected-image-backend.md) — terminal backend matrix.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — native
  fallback.
