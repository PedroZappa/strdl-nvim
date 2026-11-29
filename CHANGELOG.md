# Changelog

All notable changes to `strdl.nvim` are recorded here. This project has not
published a first release yet; entries below describe the unreleased working
tree.

## Unreleased

### Added

- WP0/WP1: documentation baseline, `.strudel`/`.strdl` filetype support,
  ABI 15 Tree-sitter query registration, config validation/migration, health
  checks, and `:StrdlInfo`.
- WP2: published-v1 `strudel-lsp-server@1.0.0` stdio lifecycle through built-in
  `vim.lsp`, exact settings forwarding, capability-gated editing UX, diagnostics
  controls, and `:StrdlRestartLsp`.
- WP3: versioned `strdl/1` helper protocol, provider state machine, explicit
  autoplay consent, latest-wins eval coalescing, bounded reconnect/backoff,
  reason-bearing status/log events, full handshake in health, and helper-side
  reattach after disconnect.
- WP4: deterministic visual protocol and frame validation, bounded Lua stream
  state/backends/native renderer, source-tagged visual windows, and thin visual
  commands.
- WP5: canonical Lua API and command wrappers, whole-buffer default eval,
  explicit fragment composition, bounded history, refresh-only auto-eval with
  cancellation, eval marks, logs, and versioned `User` autocommands.
- WP6: snippet discovery with metadata, optional Telescope extension,
  action-identical `vim.ui.select` fallback, syntax-highlighted previews, and
  no auto-eval-on-pick.
- WP7: named deterministic test layers, first-release CI workflow, opt-in real
  LSP/Telescope/ABI/engine scripts, this changelog, and the release checklist in
  `docs/RELEASE.md`.
- WP8: advisory eval/frame/event/control counters, bounded helper-event
  backpressure, strict control priority with helper-side cancellation,
  structured/redacted logs, versioned event/status schemas, a measured
  `:StrdlPerf`, and a local JSON `health_report()`.

### Known limitations

- WP3 and WP4 remain PARTIAL until real hidden-Chromium startup and capture are
  verified with local bundled Strudel assets.
- WP5 and WP6 remain PARTIAL until real-engine/Telescope verification and the
  full dashboard/glossary land in later work.
- WP8 is PARTIAL: advisory timing measurement and real-engine/high-rate
  verification remain. WP9–WP13 are post-first-release work and are not claimed
  here.
