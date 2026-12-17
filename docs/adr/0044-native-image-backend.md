# ADR-0044: Native `vim.ui.img` inline image backend

- **Status:** Accepted
- **Date:** 2026-12-10
- **Relates to:** [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0042](0042-layered-visualization-engine.md),
  [R-85 (archived)](../archive/ROADMAP-2026-12-17.md#r-85--make-vimuiimg-the-first-class-inline-visual-backend)

## Context

ADR-0041 made `image.nvim` the only inline renderer when the supported floor was
Neovim 0.12.6 and `vim.ui.img` did not exist. Neovim 0.13 shipped `vim.ui.img`
as
an experimental built-in API. Verified from the official 0.13 runtime source:

- `vim.ui.img.set(bytes, opts)` displays PNG bytes and returns a placement id;
  `set(id, opts)` updates an existing image; `get(id)` reads options; `del(id)`
  deletes one image and `del(math.huge)` deletes all.
- Options are `row` and `col` (1-indexed), `width` and `height` (cells), and
  `zindex`. The API is PNG-only and uses the Kitty graphics protocol.
- It has no buffer/window binding: the plugin must compute screen placement and
  maintain it through scroll, resize, folds and window changes.
- `_supported(opts)` queries terminal capability and blocks up to a timeout;
  `:checkhealth vim.health` reports terminal support.
- All images are deleted on `VimLeavePre`.

Locally, `vim.ui.img` is present in Neovim 0.13.0. `image.nvim` requires an
external plugin and, on this machine, several local patches to avoid cursor
jumps
and virtual-line flicker. That external dependency and patch burden is no longer
justified.

## Decision

- `vim.ui.img` becomes the sole renderer for inline `@strudel/draw` canvas PNG
  frames on Neovim 0.13+.
- The renderer contract from ADR-0042 stays: the visual runtime emits
  `visual_image` events with local PNG paths; a native renderer translates them
  into `vim.ui.img.set` calls and maintains placement.
- Config accepts only `false` or `'vim.ui.img'` for
  `visual.inline.image_backend`. `image.nvim` is removed from config, code,
  docs, tests, release notes and the local dotfiles fork.
- Neovim 0.11/0.12 remain supported for editing, LSP, snippets and audio. On
  those versions inline visuals are unavailable and one non-modal notice is
  emitted; there is no text/ASCII fallback and no external image plugin.
- The API is experimental: the plugin must feature-detect it, never enable it
  silently on unsupported Neovim/terminals, and keep all real-terminal behavior
  in opt-in checks. The required gate uses fakes only.

## Consequences

- No external image plugin is required for visuals on Neovim 0.13+; local
  patches to image.nvim are retired.
- Visual placement now depends on screen coordinates and must be refreshed on
  scroll/resize/window changes instead of relying on image.nvim extmarks.
- Kitty-protocol terminal support (including tmux passthrough) is required for
  visible images; Ghostty, Kitty and WezTerm are the practical targets. iTerm2
  and Sixel are out of scope for this decision.
- The ADR-0041 premise is superseded only for the renderer choice; its
  image-only, no-text-fallback, no-window contract is retained.
- Upstream API changes are a risk while `vim.ui.img` is experimental; the
  renderer must fail loudly and non-modally rather than guess a changed
  contract.

## Alternatives considered

- **Keep image.nvim as default:** rejected because the user asked to sunset it
  and local patches were needed for stable inline rendering.
- **Dual backend with automatic fallback:** rejected; it preserves the
  dependency and two placement models. A single backend keeps the contract
  auditable.
- **Bump the Neovim floor to 0.13:** rejected by the user; 0.11/0.12 keep
  audio/editing support with a clear notice for visuals.
- **Implement Sixel/iTerm2 backends:** rejected as out of scope; `vim.ui.img`
  is currently PNG/Kitty-only.
