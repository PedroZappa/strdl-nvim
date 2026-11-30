# Changelog

All notable changes to `strdl.nvim` are recorded here. `v0.1.0` was tagged and
published on 2026-11-30 at release commit `e330338`.

## Unreleased

### Added

- WP11: local-only WAV, PNG, and redacted JSONL event-log export behind explicit `runtime.io.export` gates, with client/helper path containment and WAV audio reinitialization.
- WP11: opt-in OSC/WebMIDI configuration, validated `runtime.audio` knobs gated on the handshake-reported `@strudel/web` version, public `strdl.export_*` / `strdl.configure_*` APIs, and thin `:StrdlExport*` / `:StrdlConfigure*` commands. All external I/O is off by default.
- WP10: data-only `.strdl/config.json` discovery with explicit `setup()` > project > defaults precedence, non-fatal rejection of unsupported versions and executable/unknown keys, and structured `StrdlLog` reasons.
- WP10: deterministic snippet entries with stable `snippet:` ids, `// @strdl` metadata (`-- @strdl` compatibility alias), session-scoped external-path trust via `strdl.workspace.accept_external(path)`, and bounded versioned recents/favorites under `stdpath('data')` with `workspace.store_state = false` as the opt-out.
- WP10: local sample browsing with stable `sample:` ids through `strdl.samples('local:', opts)`, `strdl.samples_available(opts)`, `:StrdlSamples [filter]`, and the `strdl` Telescope `samples` export, sharing the snippet picker/fallback with no remote fetch or auto-evaluation.
- WP9: vendored `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` locally with their AGPL licenses, mapped the hidden page to local assets, exposed `initHydra`/`clearHydra`/`H` with a same-origin `src`, and tagged the Hydra canvas for source-aware capture. See [ADR-0021](docs/adr/0021-hydra-local-assets.md).
- WP9: added `make real-engine-hydra` and `tests/unit/hydra_spec.lua`; the opt-in real check captured a 160x90 Hydra PNG frame from the hidden local engine with no network fetch.

### Fixed

- WP10: accepted directories now authorize descendant files, `deny` mode refuses explicit acceptance, and symlinks resolve before trust comparison.

## [0.1.0] - 2026-11-30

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
- WP4: the opt-in real-engine smoke now asserts a real `draw`/`pianoroll` PNG
  frame and its versioned `visual_frame` transport metadata.
- WP5: the opt-in `make real-engine-controls` verification for real no-autostart
  evaluation, stop cancellation, and the panic control sequence outside required
  gates.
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
  `:StrdlPerf`, a local JSON `health_report()`, the `make perf-advisory`
  timing tool, helper event-dispatch counters, and the opt-in
  `make real-engine-perf` verification outside required gates.
- WP9: six canonical draw views, focus-window projection with prior-window
  restore, helper-side `visual.snapshot` with buffered-frame fallback,
  validated `visual.accessible` settings, accessible native/backend output, and
  structured event summaries. Hydra asset vendoring remained gated on
  licensing/version approval at v0.1.0 and was completed under Unreleased.

### Fixed

- WP3: an unavailable hidden engine now fails `connect` with an actionable
  `engine_unavailable` error instead of reporting a false `ready` state.
- WP3: structured `strudel.log` DOM events are bridged to versioned `StrdlLog`
  envelopes, with the page binding installed before navigation.
- WP3: handshake resolves the configured/discovered Chromium version at hello
  time; unresolved package or Chromium versions produce an explicit health
  warning, and `:checkhealth` prints capability values.
- WP3: the hidden helper page is served from a loopback HTTP server so locally
  vendored ESM bundles load without a network request or `file://` CORS failure,
  and evaluation now sets mirror code before calling Strudel's evaluator.
- WP5: the opt-in real control check now waits for a new `evaluating` status and
  delayed engine entry before sending `stop`, so it verifies post-start
  cancellation instead of a pre-start queued cancel.
- WP6: the opt-in ABI check supports both the Neovim 0.11 ABI function API and
  the 0.12 numeric field, and now asserts active highlighting instead of
  skipping on current Neovim.
- WP7: the opt-in real LSP smoke now blocks for server attach and response using
  the registered client name instead of exiting before async events, with a
  deterministic regression guard.
- WP7: client capabilities now explicitly assert every v1 exclusion when older
  Neovim baselines omit unsupported keys, with a regression guard for the 0.11
  matrix.

### Verified

- WP3: `STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh` passed
  against local Chromium with pinned `@strudel/web@1.3.0`,
  `@strudel/repl@1.3.0`, and `@strudel/draw@1.2.6`; handshake, connect,
  evaluate, and quit completed with no `eval_error`.
- WP4: the same smoke captured a valid PNG `visual_frame` for `draw`/`pianoroll`
  from bundled local assets, with matching dimensions and byte count, then
  stopped the stream cleanly.
- WP5: `NO_COLOR=1 make real-engine-controls` verified a real no-autostart
  evaluation, client-visible stop cancellation with `control_cancelled`, and the
  `mute`/`stop`/`hush` panic sequence against hidden Chromium; no `eval_error`
  was emitted and the result is in `docs/TEST_PLAN.md`.
- WP5: `NO_COLOR=1 make perf-advisory` recorded advisory eval latency and
  observed frame throughput fps on local fakes; the table is in
  `docs/TEST_PLAN.md`.
- WP8: `NO_COLOR=1 make perf-advisory` completed on local fake LSP/engine/frame
  sources with no budget overruns, no missed timer ticks, and no telemetry; the
  median/p95 table is in `docs/TEST_PLAN.md`.
- WP8: `NO_COLOR=1 make real-engine-perf` verified 140 real hidden-engine draw
  frames, three heavier no-autostart evaluations, and helper event samples
  capped at 128; the result is in `docs/TEST_PLAN.md`.
- WP6: opt-in real Telescope verification registered the `strdl` extension with
  all three shared actions; the pinned `tree-sitter-strudel@2.0.2` parser
  produced 14 active `highlights.scm` captures under ABI 15.
- WP7: `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh` passed against
  isolated published `strudel-lsp-server@1.0.0`; an advisory run with `1.1.0`
  also passed without changing the locked pin.
- WP7: required GitHub Actions run 46315070324 passed all four Linux/macOS,
  Neovim 0.11/stable, Node 24 jobs at candidate commit `670e07a`; advisory
  jobs were skipped and no tag or release was published.
- WP8: required GitHub Actions run 46315665788 passed the same four jobs at
  code commit `1c44c25`; run 46380252373 passed them at release commit
  `e330338`, after which `v0.1.0` was tagged and published.

### Known limitations

- WP4 is DONE; real Hydra capture remained gated on licensing/version approval
  at v0.1.0, while the WP9 six-view/focus/snapshot/accessibility core was
  implemented. The gate was cleared later under Unreleased.
- WP5 is DONE; the full tutorial/dashboard/glossary/troubleshooting UX is WP12
  work and is not claimed here. WP6 is DONE; snippet trust/recents/favorites and
  sample browsing are implemented in the WP10 increment under Unreleased.
- WP7 is DONE: required CI passed all four platform/version jobs in run
  46315070324 at candidate commit `670e07a`; the v0.1.0 tag and GitHub release
  were published later.
- WP8 is DONE: required CI run 46380252373 passed at release commit `e330338`,
  and tag `v0.1.0` plus the GitHub release are published; local synthetic timing
  and opt-in real hidden-engine verification are recorded in `docs/TEST_PLAN.md`.
  WP9–WP13 are post-first-release work and are not claimed here.
