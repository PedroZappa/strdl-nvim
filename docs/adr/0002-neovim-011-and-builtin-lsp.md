# ADR-0002: Target Neovim 0.11+ with built-in LSP

- **Status:** Accepted
- **Date:** 2026-11-29
- **Implementation note:** `K` (hover) and `gd` (definition) are now mapped by
  default as conventional LSP bindings; the `gr*` defaults remain untouched.
  `keymaps.enable = false` opts out.

## Context

Neovim 0.11 provides `vim.lsp.config()` and `vim.lsp.enable()`, built-in
defaults for diagnostics, completion, `gr*` mappings, semantic tokens, and
folding. The Strudel grammar emits Tree-sitter ABI 15, which modern Neovim
builds support. Requiring `nvim-lspconfig` adds an unnecessary dependency and
another config path to maintain.

## Decision

- Minimum supported version: **Neovim 0.11**.
- Use built-in `vim.lsp` APIs; do not require `nvim-lspconfig`.
- Ship `lsp/strudel_lsp.lua` in `runtimepath`.
- Add a `vim.lsp.start()` fallback for 0.10 only if support is explicitly
  requested later.
- Do not override Neovim's global `gr*` defaults or `K` without user opt-in.

## Consequences

- Implementation is simpler and matches the LSP repo's own Neovim smoke client.
- Users on 0.10 are unsupported in the first release.
- Health checks must report Neovim version and Tree-sitter ABI.
- Tests should run against Neovim 0.11 and the current stable release.

## Alternatives considered

- Support 0.10 from day one: rejected due to extra compatibility branches.
- Require Neovim nightly: rejected because no unstable APIs are needed.
- Depend on `nvim-lspconfig`: rejected as an unnecessary runtime dependency.

## Related decisions

- [ADR-0017](0017-linux-macos-first-release-platforms.md) — platform and Node CI
  scope.
- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — mapping policy (`grr`,
  no bare `gr`).
