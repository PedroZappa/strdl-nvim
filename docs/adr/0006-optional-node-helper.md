# ADR-0006: Make the Node/helper optional

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The LSP server requires Node, so Node is already part of the full environment.
The runtime/engine helper adds packaging and debugging complexity, and some
users may only want editor/LSP features. The user chose optional helper
dependencies rather than a mandatory full runtime stack or additional Neovim
plugins.

## Decision

- Tree-sitter and LSP work without the helper.
- Runtime, audio, and visual features require the helper and a headless
  CDP-capable browser.
- `runtime.enable = false` and provider `noop` are supported first-class modes.
- `:checkhealth strdl` distinguishes missing server, parser, helper, browser,
  image backend, and Telescope.
- No Neovim plugin is required at runtime. Telescope and image plugins are
  optional and auto-detected.

## Consequences

- The plugin has a clear degraded mode.
- Docs and CI must test both helper-present and helper-absent paths.
- Runtime failures must never break LSP attach or buffer setup.
- The helper needs its own versioned contract: see
  [ADR-0013](0013-versioned-helper-protocol.md).

## Alternatives considered

- Helper required: rejected because it blocks editor-only users.
- No external helper at all: rejected because no native Neovim path to Web
  Audio, draw, or Hydra is defined.
- Accept `nvim-lspconfig`, `plenary.nvim`, or mandatory image/Telescope plugins
  as dependencies: rejected under the dependency policy.

## Related decisions

- [ADR-0012](0012-explicit-autoplay-consent.md) — helper-enforced consent gate.
- [ADR-0013](0013-versioned-helper-protocol.md) — handshake and stability tiers.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — helper/Chromium ownership.
- [ADR-0017](0017-linux-macos-first-release-platforms.md) — platform scope.
