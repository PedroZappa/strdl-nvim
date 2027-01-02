# Plugin Skeleton and Interface Contracts

**Status: design contract for the implemented plugin.** All work packages
WP0–WP13 are complete. WP10 implements data-only project config, stable
snippet/sample ids, session-scoped trust, bounded versioned state under
`stdpath('data')`, and local sample browsing through the shared picker. Visuals
are image-only inline per [ADR-0041](adr/0041-image-only-inline-visuals.md):
text renderers, managed windows/layouts, and backend fallbacks are removed. This
document owns the canonical configuration schema, API/command surface, protocol
envelopes, and visual/session contracts;
[`docs/IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) is the completed
work-package record, [`docs/USER_MANUAL.md`](USER_MANUAL.md) is the guided user
reference, and [`doc/strdl.txt`](../doc/strdl.txt) is the in-editor reference.
Real-browser, real-server, real-Telescope, device I/O, and timing measurements
are opt-in and are reported in [`docs/TEST_PLAN.md`](TEST_PLAN.md); no required
gate uses them.

This file supersedes older browser-attach-first wording elsewhere in the
repository. The current default runtime is **headless**: a local Node helper
owns a hidden/headless Chromium instance. Attaching to a visible browser remains
a deferred, advanced-only path.

## Locked baseline for this skeleton

- Neovim **0.11+** with built-in `vim.lsp`; no required `nvim-lspconfig`.
- LSP target: published **`strudel-lsp-server@1.9.4`**, **stdio only**. Only
  `strudelLsp.diagnostics.enabled`, `strudelLsp.diagnostics.severity`, and
  `strudelLsp.inlayHints.enabled` are forwarded.
- Tree-sitter: **ABI 15**, parser pin **`3.0.2`**, language `strudel`, scope
  `source.strdl`; query ownership limited to `highlights.scm` and `locals.scm`.
- Runtime default: **`headless`** provider. A local Node helper owns a
  hidden/headless Chromium instance; no visible browser window is required.
  `custom` and `noop` remain first-class extension/degraded modes. The old
  browser-attach provider is deferred/advanced only.
- Visuals are first-class but image-only: real `@strudel/draw` canvas PNG frames
  arrive as `visual_image` events and are placed inline by `vim.ui.img`. An
  opt-in Hydra source is inline by default and can use a whole-window background
  behind text (ADR-0060). There is no native/ASCII renderer, no managed
  window/layout, and no backend fallback (ADR-0041/0044).
- Evaluation default: whole-buffer canonical eval. Fragments are explicit and
  composed with top-level declarations/imports; `should_hush = false` for
  fragments, `true` for whole-buffer replacement.
- Autoplay is never implicit: `runtime.engine.autoplay_gesture` defaults to
  `false`; consent is per session and is never persisted.
- **No telemetry** is emitted by the plugin or helper. First release targets
  **Linux and macOS** only.
- Config contract: `config_version = 1`; fields and methods below are
  contractual, and the status above identifies the implemented subset.

---

## 1. Skeleton file tree (includes planned files)

```text
strdl.nvim/
├── README.md
├── CHANGELOG.md
├── LICENSE
├── SPEC.md
├── .github/
│   └── workflows/
│       └── test.yml
├── doc/
│   └── strdl.txt
├── docs/
│   ├── IMPLEMENTATION_PLAN.md
│   ├── PLUGIN_SKELETON.md
│   ├── RELEASE.md
│   ├── TEST_PLAN.md
│   └── adr/
│       ├── README.md
│       ├── 0001-plugin-identity.md
│       ├── 0002-neovim-011-and-builtin-lsp.md
│       ├── 0003-abi15-parser-and-query-ownership.md
│       ├── 0004-browser-cdp-runtime-bridge.md
│       ├── 0005-whole-buffer-eval-and-fragment-composition.md
│       ├── 0006-optional-node-helper.md
│       ├── 0007-published-lsp-v1-contract.md
│       ├── 0008-hidden-headless-engine.md
│       ├── 0009-in-neovim-visual-pipeline.md
│       ├── 0010-auto-detected-image-backend.md
│       ├── 0011-telescope-snippets-extension.md
│       ├── 0012-explicit-autoplay-consent.md
│       ├── 0013-versioned-helper-protocol.md
│       ├── 0014-session-lifecycle-and-cleanup.md
│       ├── 0015-evaluation-policy-and-api-parity.md
│       ├── 0016-visual-source-window-and-accessibility-contract.md
│       ├── 0017-linux-macos-first-release-platforms.md
│       ├── 0018-project-config-and-snippet-trust.md
│       └── 0019-capture-export-and-external-io.md
├── ftdetect/
│   └── strudel.lua
├── ftplugin/
│   └── strudel.lua
├── lsp/
│   └── strudel_lsp.lua
├── queries/
│   └── strudel/
│       ├── highlights.scm
│       └── locals.scm
├── plugin/
│   └── strdl.lua
├── lua/
│   ├── strdl/
│   │   ├── init.lua
│   │   ├── config.lua
│   │   ├── health.lua
│   │   ├── filetype.lua
│   │   ├── metadata.lua
│   │   ├── ts.lua
│   │   ├── lsp.lua
│   │   ├── keymaps.lua
│   │   ├── commands.lua
│   │   ├── eval.lua
│   │   ├── logs.lua
│   │   ├── ui.lua
│   │   ├── api.lua
│   │   ├── session.lua
│   │   ├── workspace.lua
│   │   ├── export.lua
│   │   ├── snippets.lua
│   │   ├── visual.lua
│   │   ├── source_map.lua
│   │   ├── telescope.lua
│   │   ├── editor/
│   │   │   ├── init.lua
│   │   │   ├── decorations.lua
│   │   │   ├── interactions.lua
│   │   │   ├── editing.lua
│   │   │   ├── providers.lua
│   │   │   ├── advanced.lua
│   │   │   ├── navigation.lua
│   │   │   ├── documentation.lua
│   │   │   ├── semantic.lua
│   │   │   └── panels.lua
│   │   ├── runtime/
│   │   │   ├── init.lua
│   │   │   ├── protocol.lua
│   │   │   ├── headless.lua
│   │   │   ├── custom.lua
│   │   │   └── noop.lua
│   │   └── visual/
│   │       ├── runtime.lua
│   │       ├── widgets.lua
│   │       ├── native_img.lua
│   │       ├── current_token.lua
│   │       ├── source_highlight.lua
│   │       └── extmark_probe.lua
│   └── telescope/
│       └── _extensions/
│           └── strdl.lua
├── runtime-helper/
│   ├── package.json
│   ├── package-lock.json
│   ├── index.mjs
│   ├── protocol.mjs
│   ├── browser.mjs
│   ├── engine.mjs
│   ├── visuals.mjs
│   ├── events.mjs
│   └── public/
│       └── index.html
└── tests/
    ├── minimal_init.lua
    ├── fixtures/
    │   ├── lsp/smoke.strudel
    │   └── snippets/
    ├── integration/
    │   ├── real_headless_engine.sh (opt-in)
    │   ├── real_engine_perf.mjs (opt-in)
    │   ├── real_engine_controls.mjs (opt-in)
    │   ├── real_lsp.sh + real_lsp.lua (opt-in)
    │   ├── real_telescope.sh + real_telescope.lua (opt-in)
    │   ├── abi_check.sh + abi_check.lua (opt-in)
    │   └── lsp_v1_spec.lua (planned)
    ├── unit/
    │   ├── config_spec.lua
    │   ├── config_migration_spec.lua
    │   ├── command_registry_spec.lua
    │   ├── eval_scope_spec.lua
    │   ├── eval_policy_spec.lua
    │   ├── fragment_composition_spec.lua
    │   ├── runtime_spec.lua
    │   ├── runtime_protocol_spec.lua (planned split)
    │   ├── session_lifecycle_spec.lua (planned split)
    │   ├── snippets_spec.lua
    │   └── telescope_spec.lua
    ├── visual/
    │   ├── widgets_spec.lua
    │   ├── runtime_spec.lua
    │   └── inline_image_spec.lua
    ├── integration/
    │   ├── lsp_v1_spec.lua
    │   ├── headless_runtime_spec.lua
    │   ├── real_headless_engine.sh (opt-in, not a required gate)
    │   ├── real_engine_perf.mjs (opt-in, not a required gate)
    │   ├── real_engine_controls.mjs (opt-in, not a required gate)
    │   ├── real_inline.mjs (opt-in, not a required gate)
    │   └── telescope_extension_spec.lua
    ├── fixtures/
    │   ├── patterns/
    │   │   ├── whole_buffer.strudel
    │   │   └── fragment.strdl
    │   ├── protocol/
    │   │   ├── requests.jsonl
    │   │   ├── responses.jsonl
    │   │   └── events.jsonl
    │   └── snippets/
    │       ├── drums.strudel
    │       └── bass.strdl
    ├── harness/
    │   ├── fake_lsp.lua
    │   └── fake_runtime.lua
    └── helper/
        ├── harness.mjs
        ├── protocol.test.mjs
        ├── engine.test.mjs
        ├── run.mjs
        └── visuals.test.mjs (planned)
```

WP3 implemented the runtime files above. The helper lockfile and `visuals.mjs`
now exist; the test splits listed here as planned were folded into
`tests/unit/runtime_spec.lua` and `tests/helper/`. The hardening increment adds
reconnect/backoff, reason-bearing events/logs, handshake health output, and
helper-side reattach; `tests/integration/real_headless_engine.sh` is opt-in and
excluded from the required suite.

Notes on the file tree:

- `queries/strudel/` intentionally contains only `highlights.scm` and
  `locals.scm`; no `injections.scm`, `tags.scm`, `folds.scm`, or `indents.scm`
  are planned.
- `lsp/strudel_lsp.lua` is a config module loaded through `runtimepath`; it does
  not implement a language server.
- `runtime-helper/browser.mjs` would own the hidden Chromium instance for the
  `headless` provider. It is not a user-facing browser-attach bridge.
- No file for the old visible-browser attach provider is planned in the initial
  skeleton; that mode is deferred/advanced only.
- `lua/strdl/session.lua` implements the named-session contract from section 11
  (WP13); `lua/strdl/export.lua` implements the section 11.4 gates, and
  `lua/strdl/workspace.lua` implements the data-only project-config, trust, and
  state contract.

---

## 2. Module responsibility table

| Module | Responsibility |
| --- | --- |
| `plugin/strdl.lua` | Thin Vim `plugin/` entry point; calls `require('strdl').setup()` with documented defaults and defers to explicit `setup(opts)` when provided. |
| `lua/strdl/init.lua` | Public entry point; validate/merge config and coordinate subsystem setup. |
| `lua/strdl/config.lua` | Defaults, `config_version = 1` validation and migration, project-config precedence, LSP settings whitelist, runtime/visual/snippet defaults. |
| `lua/strdl/filetype.lua` | Register `.strudel` / `.strdl` as filetype `strudel`; coordinate buffer setup. |
| `lua/strdl/metadata.lua` | Insert or update the bounded `// @strdl title\|tags\|description` header in a Strudel buffer in one undoable edit; sanitizes values, reuses the snippet parser dialect, never evaluates (R-102). |
| `ftdetect/strudel.lua` | Runtimepath file-detection hook calling into `lua/strdl/filetype.lua`. |
| `ftplugin/strudel.lua` | Per-buffer options, comments, folds, Tree-sitter start, keymaps, LSP attach hooks. |
| `lua/strdl/ts.lua` | ABI 15 guard, parser `3.0.2` pin, language `strudel` registration, `source.strdl` scope, query loading, node/range helpers. |
| `lsp/strudel_lsp.lua` | Export a `vim.lsp.Config`-compatible table for `strudel-lsp-server@1.9.4` over stdio. |
| `lua/strdl/lsp.lua` | `vim.lsp.config()` / `vim.lsp.enable()` lifecycle, attach hooks, capability gating, exact settings sync, diagnostics policy. |
| `lua/strdl/editor/editing.lua` | Mini-notation spans and step navigation in the opt-in editor engine; mini-notation completion and hover stay with the LSP and are never reparsed with a custom parser. |
| `lua/strdl/keymaps.lua` | Leader mappings including `<leader>se` (auto eval) plus standard LSP `K` (hover) and `gd` (definition); rely on Neovim 0.11 built-in `grr` for references and never map bare `gr`. |
| `lua/strdl/commands.lua` | Defines each `:Strdl*` command and routes it to the Lua API. |
| `lua/strdl/editor/init.lua` | Opt-in editor engine facade (ADR-0032): provider registration/lifecycle, buffer cleanup autocmds, shutdown, status. |
| `lua/strdl/editor/decorations.lua` | Namespace-owned extmark API: range highlights, virtual text/lines, priorities, batched apply, removal and cleanup. |
| `lua/strdl/editor/interactions.lua` | Cursor-aware context aggregation from provider handlers and `textDocument/hover`; one managed float with explicit close/lifecycle rules. |
| `lua/strdl/editor/editing.lua` | Opt-in mini-notation spans and step navigation, structural scope selection reusing `eval.node_range`, bracket matching, and single-line indent. No default mappings. |
| `lua/strdl/editor/providers.lua` | Independently enableable LSP, Tree-sitter, Inspector, Formatter, and Reference adapters over the shared context interface; formatter is a capability-gated LSP adapter, not a shim. |
| `lua/strdl/mcp.lua` | Default-off, read-only JSON-RPC 2.0 client for the external `strudel-mcp` stdio server (ADR-0064): lazy spawn, `initialize` handshake, bounded request ids and timeouts, line framing, `strudel_lookup` / `strudel_inspect` tools and `resources/list` / `resources/read` (including `doc()` for full guide/entity documents), explicit error tables, and `stop()` / `status()`. Injected fake transport in tests. |
| `lua/strdl/reference.lua` | Lazily decodes the offline `@strudel/reference` dataset and supplies bounded hover context, read-only entries/categories, and full detail; opt-in and never replaces LSP hover. |
| `lua/strdl/sidebar.lua` | Enabled-by-default native right-hand `strdl://sidebar` with five tabbed sections (patterns, sounds, reference, settings, export), resizable split, immediate left-side hover, and session-only validated settings; Settings also carries deduplicated live runtime status, advisory counters and event schemas (ADR-0101); pattern folders are foldable with a folder icon, and the Reference catalogue lists every method in foldable, folder-icon-prefixed categories (no entry is omitted); the Reference catalogue fits as many method columns as the sidebar width allows (one up to four), all navigable with `<Left>`/`<Right>`, with long names shortened only when more than one column fits; file and method rows optionally use already-installed nvim-web-devicons icons with a built-in glyph fallback (ADR-0048); no required dependency and no auto-evaluation. |
| `lua/strdl/data/reference.json` | Generated, attributed offline catalogue from `strudel-atlas` canonical exports plus editor-owned visual-widget, send-surface and runtime facts (ADR-0086); rebuilt only by `make reference-refresh`. |
| `lua/strdl/source_map.lua` | Shared Strudel intelligence: records `StrdlEvalPre` source anchors per session and resolves them for runtime consumers; row-following anchor and per-code-line extmarks keep stored rows and offset-to-line mapping current after line insertions or deletions above or inside the evaluated code. |
| `lua/strdl/visual/runtime.lua` | Image-only visual consumer: subscribes to `visual_image`, resolves widget rows from the shared source anchor, places images through `inline_image`, clears them on stop/disconnect/shutdown, and emits one notice when rendering is unavailable. |
| `lua/strdl/visual/widgets.lua` | ABI 15 parser-based detection of chained graphics widget calls (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, plugin-specific `_animate`) for source rows. No text rendering. |
| `lua/strdl/visual/native_img.lua` | `vim.ui.img` inline PNG placement from local helper-generated paths, with per-widget cleanup and placement refresh. |
| `lua/strdl/visual/source_highlight.lua` | Standalone editor decoration (ADR-0045) for the currently sounding mini-notation token: filters active helper events, maps exact `source_range` offsets, fills the token background in the hap's colour with readable text, and clears on stop/disconnect. No image backend or Editor Engine dependency. Renders the active arrange section as a range extmark only, without virtual text (ADR-0088). |
| `lua/strdl/visual/section_float.lua` | Non-focusable, mouse-transparent top-right HUD float showing the live arrange section and cycle progress; anchored a fixed inset from the code buffer's right edge so sidebar open/close moves it with the buffer (ADR-0088). |
| `lua/strdl/console_float.lua` | Non-focusable, mouse-transparent bottom-right float toggled by `:StrdlConsole` (`strdl.console()`); snapshots and streams bounded `StrdlLog` entries formatted through `strdl.logs.format_entry`, anchored a fixed inset from the code buffer's bottom-right edge (ADR-0101). |
| `lua/strdl/mixer.lua` | Opt-in global mixer presets over upstream numeric Strudel buses (ADR-0094, ADR-0095): vetted chain validation, bounded JSON extension presets, marker-delimited single-undo block generation with dry compensation, declaration-order per-instrument mix stacks wired into `arrange`, active-preset refresh, toggle memory, dry-only strips for unsent tracks, additive `:StrdlMixerBus` effect buses, static/sliders bus variants and per-preset variant toggles carrying tuned parent-method values. |
| `lua/strdl/visualization/core/` | Renderer-free visualization foundation (ADR-0042/R-65): normalized events, timeline, viewport, coordinates, colors, and update scheduling. No image backend or Neovim window dependency. |
| `lua/strdl/visualization/core/history.lua` | Bounded event history with deduplication, lookahead/lookbehind pruning, future-event invalidation, and cleanup. |
| `lua/strdl/visualization/core/painters.lua` | Deterministic painter registry with priority/order, enable/disable, collect, and clear. |
| `lua/strdl/visualization/core/collector.lua` | Shares one visible event view across painters, tracks dirty frames, reports painter errors, and cleans up state. |
| `lua/strdl/visualization/backends/interface.lua` | Minimal backend contract (frame, rect, line, circle, ellipse, text, color, alpha, resize, cleanup) and validating wrapper/fake; no rendering implementation. |
| `lua/strdl/visualization/init.lua` | Versioned facade over the renderer-free core and visualizers; no side effects and no runtime wiring yet. |
| `lua/strdl/visualization/visualizers/roll.lua` | Shared backend-independent roll geometry used by piano roll and punchcard. |
| `lua/strdl/visualization/visualizers/pianoroll.lua` | Direct, call-site piano-roll visualizer; emits backend-compatible drawing operations. |
| `lua/strdl/visualization/visualizers/punchcard.lua` | Painter-based punchcard visualizer; transformation-aware and reuses mini-notation/source-range data. |
| `lua/strdl/visualization/visualizers/spiral.lua` | Backend-independent spiral geometry with rotation, fade, playhead, and bounded segment generation. |
| `lua/strdl/visualization/visualizers/pitchwheel.lua` | Backend-independent pitchwheel geometry with EDO/root, flake and polygon modes, circles, and interval labels. |
| `lua/strdl/visualization/visualizers/animate.lua` | Backend-independent pattern animation: smear encoding, rect/ellipse geometry, pure parameter transforms, and an explicit cancelling session lifecycle. |
| `lua/strdl/visualization/visualizers/scope.lua` | Backend-independent time-domain waveform geometry from bounded analyser samples, with upstream trigger alignment and baseline fallback. |
| `lua/strdl/visualization/visualizers/spectrum.lua` | Backend-independent frequency-domain bar geometry from bounded analyser samples with dB normalization. |
| `lua/strdl/visualization/editor.lua` | Opt-in bridge from `pattern_events` source ranges to Editor Engine decorations via `source_map` and reused mini-notation spans; inline images remain the only presentation surface. |
| `lua/strdl/visualization/backends/capabilities.lua` | Advisory terminal capability hints and graceful backend fallback; does not switch protocols, run external commands, or install anything. |
| `lua/strdl/editor/advanced.lua` | Opt-in R-50 aggregator sharing the engine setup/shutdown lifecycle. |
| `lua/strdl/editor/navigation.lua` | Fast jumps between mini strings, logical blocks, and top-level statements; no buffer mutation. |
| `lua/strdl/editor/documentation.lua` | Adds live-set shortcut documentation to the R-46 hover float. |
| `lua/strdl/editor/semantic.lua` | Bounded, colorscheme-friendly advisory decoration layers from diagnostics, mini spans, and the source anchor. |
| `lua/strdl/editor/panels.lua` | Reusable managed float panel plus a bounded live-set status panel. |
| `lua/strdl/eval.lua` | Scope resolution (default `buffer`), explicit `bufnr`, fragment composition, parse/size safety, `should_hush` policy, bounded history, latest-only coalescing, auto-eval cancellation. |
| `lua/strdl/logs.lua` | Bounded runtime log/error buffers, structured refusal/consent-denial entries, quickfix/scratch presentation, coalescing. |
| `lua/strdl/ui.lua` | Statusline component, eval extmarks, non-modal warnings/skipped notices, `:StrdlInfo` data collection. |
| `lua/strdl/api.lua` | Stable programmatic wrappers behind the public API, including `grant_autoplay`, `perf`, `health_report`, and `health`. |
| `lua/strdl/perf.lua` | Advisory eval/frame/event/control counters, bounded duration samples, and status-derived queue depths. |
| `lua/strdl/log.lua` | Leveled structured log entries with redaction and one-time `debug.include_code` warning. |
| `lua/strdl/events.lua` | Versioned schemas and emission for the five `User` autocommands. |
| `lua/strdl/status.lua` | Versioned runtime status schema used by `strdl.status()` and health reports. |
| `lua/strdl/health_report.lua` | Local JSON health report with schema `strdl/health_report/1`. |
| `lua/strdl/session.lua` | Default `default` session, lifecycle transitions, consent state, `VimLeavePre` reaping, experimental `sessions()` registry. |
| `lua/strdl/workspace.lua` | Data-only `.strdl/config.json` loading, precedence, snippet metadata, local sample root, insert/undo semantics. |
| `lua/strdl/export.lua` | Explicit local WAV/PNG/event export and opt-in OSC/MIDI configuration through the shared runtime gates. |
| `lua/strdl/snippets.lua` | Snippet directory discovery, entry normalization, `vim.ui.select` fallback parity, load/insert/preview actions. |
| `lua/telescope/_extensions/strdl.lua` | Thin Telescope entrypoint that registers the `strdl` extension and delegates to `lua/strdl/telescope.lua`. |
| `lua/strdl/telescope.lua` | Shared picker implementation, syntax-highlighted preview, action mappings, and Telescope availability checks. |
| `lua/strdl/audio_devices.lua` | Local, read-only system output discovery (`pactl`/`aplay`/`system_profiler`) and the sidebar's filterable audio-device float picker; no browser, network or telemetry. |
| `lua/strdl/visual.lua` | Image-only visual facade: `:StrdlVisual on|off|toggle` controls inline frames, `hydra` / `hydra background` select the opt-in source, and the retired stop/summary/snapshot APIs remain no-ops. |
| `lua/strdl/runtime/init.lua` | Provider registry, session lifecycle, bounded reconnect/backoff after unexpected helper exit, re-handshake/reattach, reason-bearing status/log events, event fanout, no synced-buffer mirroring. |
| `lua/strdl/runtime/protocol.lua` | `strdl/1` envelope, request IDs, hello/consent/visibility handling, strict control serialization, latest-only eval coalescing, error normalization. |
| `lua/strdl/runtime/headless.lua` | Default provider client: spawn/own helper, hello handshake, connect to hidden engine, evaluate with explicit `bufnr`, control, subscribe to frames/events. |
| `lua/strdl/runtime/custom.lua` | Adapter for user-supplied provider tables implementing the planned provider interface. |
| `lua/strdl/runtime/noop.lua` | Editing-only provider; used when runtime is disabled or explicitly set to `noop`. |
| `lua/strdl/health.lua` | `:checkhealth strdl`: Neovim/ABI/parser/query/LSP/Node/helper/hidden-engine/vim.ui.img/config-version/consent checks plus the full negotiated handshake after start. |
| `runtime-helper/index.mjs` | Helper process entry: stdin/stdout JSON-lines loop, request dispatch, event emission. |
| `runtime-helper/protocol.mjs` | Shared `strdl/1` envelope helpers and validation. |
| `runtime-helper/metrics.mjs` | Advisory helper-side eval/frame/event/control counters with bounded samples; emitted frame envelopes increment event-dispatch counters. |
| `runtime-helper/browser.mjs` | Planned hidden/headless Chromium lifecycle and page bootstrap. |
| `runtime-helper/engine.mjs` | Planned `@strudel/web` / `@strudel/repl` bootstrap inside the hidden page. |
| `runtime-helper/visuals.mjs` | Real-canvas PNG capture, fps/byte caps, and the native event pump used to drive `visual_image`; no text rendering. |
| `runtime-helper/events.mjs` | Planned log/error/status/event bridge from page to JSON-lines stdout. |
| `runtime-helper/public/index.html` | Bundled local Strudel page loaded by the hidden engine; no public website is required by default. |
| `runtime-helper/public/logical-source.mjs` | Pure logical-statement and graphics-call scanner; keeps formatter-produced multi-line chained calls intact for evaluation, capture, and option parsing. |
| `runtime-helper/public/pianoroll-window.mjs` | Pure wrapper-parity helpers for `_pianoroll` query windows and negative-onset filtering. |
| `runtime-helper/public/punchcard-options.mjs` | Pure `_punchcard` option helper: drops the REPL tag filter that would remove every captured note, keeps the pinned fixed timeframe, and preserves all other painter settings. |
| `runtime-helper/public/scope-frame.mjs` | Pure `_scope` helpers: per-occurrence numeric analyser id assignment, bounded option normalization, trigger alignment, canvas waveform geometry, baseline fallback, and a minimal canvas painter. No DOM or analyser dependency. |
| `runtime-helper/public/spectrum-frame.mjs` | Pure `_spectrum` helpers: bounded option normalization, dB-to-bar geometry for the pinned fscope painter, no-bar baseline fallback, and a minimal canvas painter. `thickness`, `speed` and `smear` are explicit no-ops on a fresh frame. No DOM or analyser dependency. |
| `runtime-helper/public/spiral-options.mjs` | Pure `_spiral` helpers: bounded option forwarding for the pinned painter, the REPL wrapper's `size`/`size / 5` canvas geometry, and deterministic spiral point/segment geometry. The `id` tag filter is dropped for isolated captured haps. No DOM dependency. |
| `tests/*` | Headless Neovim unit/visual/picker specs, Node helper tests, local fakes/fixtures, and opt-in real integration scripts. |

Implemented `lsp/strudel_lsp.lua` shape:

```lua
return {
  name = 'strudel_lsp',
  cmd = { 'strudel-lsp-server' }, -- stdio only
  filetypes = { 'strudel' },
  root_markers = { 'package.json', '.git' }, -- plugin-chosen convention
  settings = {
    strudelLsp = {
      diagnostics = {
        enabled = true,
        severity = {
          ['syntax-error'] = 'warning',
          ['unknown-global'] = 'hint',
          ['unknown-pattern-method'] = 'hint',
          ['empty-group'] = 'warning',
          ['unmatched-close'] = 'warning',
          ['mismatched-close'] = 'warning',
          ['empty-step'] = 'warning',
        },
      },
      inlayHints = { enabled = false },
    },
  },
  capabilities = require('strdl.lsp').client_capabilities(),
  on_attach = function(client, bufnr)
    require('strdl.lsp').on_attach(client, bufnr)
  end,
}
```

Only those three `strudelLsp` keys are sent. Unknown keys are ignored by the
plugin rather than forwarded.

---

## 3. Config schema and migration

The schema is enforced at runtime. `setup(opts)` validates explicit options and
the data-only project config against defaults with `config_version = 1`;
precedence is **explicit setup > project config > defaults** (WP10).

```lua
---@class strdl.Config
---@field config_version? integer Defaults to 1.
---@field filetype string
---@field extensions string[]
---@field parser table
---@field lsp table
---@field runtime table
---@field debug table
---@field visual table
---@field snippets table
---@field workspace table
---@field session table
---@field diagnostics table
---@field keymaps table
---@field ui table

local defaults = {
  config_version = 1,

  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    pin = '3.0.2',
    language = 'strudel',
    scope = 'source.strdl',
    auto_install = false, -- opt-in; explicit require('strdl.ts').install()
  },

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.9.4',
    root_markers = { 'package.json', '.git' },
    settings = {
      strudelLsp = {
        diagnostics = {
          enabled = true,
          severity = {
            ['syntax-error'] = 'warning',
            ['unknown-global'] = 'hint',
            ['unknown-pattern-method'] = 'hint',
            ['empty-group'] = 'warning',
            ['unmatched-close'] = 'warning',
            ['mismatched-close'] = 'warning',
            ['empty-step'] = 'warning',
          },
        },
        inlayHints = { enabled = false },
      },
    },
    completion = {
      autotrigger = true,
      identifier_trigger = true,
      widget_options = true,
    },
    semantic_tokens = true,
    folding = 'treesitter', -- 'treesitter' | 'lsp'
  },

  runtime = {
    enable = true,
    provider = 'headless', -- 'headless' | 'custom' | 'noop'
    default_session = 'default',
    protocol = 'strdl/1',
    auto_connect = true,
    reconnect = true, -- bounded internal retry on unexpected helper exit; no extra keys
    timeout_ms = 10000,
    helper = false, -- false | { path = string }
    adapter = false, -- false | custom provider table
    auto_eval = false,
    engine = {
      mode = 'hidden',
      url = false,
      chromium = false, -- false = auto-detect a system browser; string = explicit path
      launch_args = {},
      cdp_port = 0,
      feed_strudel = false,
      soundfonts = { enable = false, dir = false },
      autoplay_gesture = false, -- false | 'prompt'; never auto-granted
      headless_browser = true,
    },
    eval = {
      fragment_context = 'definitions',
      autostart = true,
      should_hush = { buffer = true, fragment = false },
      auto_eval_mode = 'refresh_only', -- 'refresh_only' | 'autostart'
      on_save = true, -- eval after BufWritePost on Strudel files; toggleable
      in_flight = 'latest', -- v1: coalesced, newest wins, never concurrent
      debounce_ms = 250,
    },
    history = { max_entries = 200 },
    safety = { require_parse_ok = true, max_code_bytes = 65536 },
    performance = {
      eval_budget_ms = 16,
      frame_budget_ms = 4,
      track_metrics = true,
    },
    audio = {
      gain = 1.0,
      output_latency_ms = 20,
      max_polyphony = 16,
      multi_channel_orbits = false,
      audio_device_name = false,
      disable_worklets = false,
    },
    io = {
      osc = { enable = false, host = '127.0.0.1', port = 8080 },
      midi = { enable = false },
      export = { dir = '.strdl/export', wav = false, png = false, events = false },
    },
    -- Startup-only: seven GitHub sample maps; false keeps the runtime offline.
    network = { sample_maps = true, websocket = false },
  },

  debug = { enable = false, level = 'info', include_code = false },

  visual = {
    enable = false, -- :StrdlVisual on enables inline frames; eval is audio-only while off
    inline = { image_backend = 'vim.ui.img' }, -- vim.ui.img only; false disables visuals
    image = { fps = 12, max_frame_bytes = 1048576 },
    slider = { enable = true, mouse = true },
    -- Readability aids for opt-in full-window background visuals (ADR-0080).
    background = { scrim = true, high_contrast = true },
    source_highlight = {
      enable = true, highlight = 'StrdlVisualSource', max_entries = 256,
      fps = 30, arrange_announce = 'both',
    },
  },

  effects = {
    mixer = { enable = false, preset = 'studio', file = '.strdl/mixer.json' },
  },

  snippets = {
    dirs = {},
    builtin = true, -- shipped snippets from official Strudel docs
    trust_external = 'warn', -- 'warn' | 'allow' | 'deny'
  },

  workspace = {
    config_file = '.strdl/config.json',
    sample_root = 'samples',
    store_state = true, -- false disables recents/favorites writes
    -- false = STRUDEL_VAULT_PATH, then ~/C0D3/STRUDEL/strudel.vault
    vault_dir = false,
  },
  session = { persist = false },
  reference = {
    sidebar = {
      enable = true,
      auto_open = true, -- open automatically on Strudel FileType; false opts out
      width = 54,
      follow_cursor = true, -- Current row follows the code word; false pins only via the API
      default_section = 'reference', -- patterns|sounds|reference|console|settings
      icons = true, -- optional nvim-web-devicons file icons; falls back to text glyphs
      relative_numbers = true, -- sidebar relativenumber; n or the Settings row toggles it per session
    },
  },
  editor = {
    enable = false,
    providers = {
      lsp = true, treesitter = true, inspector = false, formatter = false,
      reference = false,
    },
    runtime_visual = true, -- image-only inline visual switch (ADR-0041)
    navigation = false,
    documentation = false,
    semantic_highlights = false,
    panels = false,
    -- ADR-0064: opt-in read-only MCP client; `command` stays in local config.
    -- ADR-0082: opt-in live context writer; `path` defaults to a run-dir path.
    mcp = {
      enable = false, command = false, timeout_ms = 5000,
      context = { enable = false, path = false, throttle_ms = 250,
        max_excerpt_bytes = 16384 },
      -- ADR-0083: opt-in muted runtime evaluation for strudel-mcp.
      runtime_eval = { enable = false, endpoint = false,
        grant_ttl_ms = 60000, max_events = 200, max_ms = 2000 },
    },
  },

  diagnostics = {
    update_in_insert = false,
    virtual_text = 'current_line',
    signs = true,
  },
  keymaps = { enable = true, textobjects = false },
  ui = {
    statusline = true,
    eval_marks = true,
    eval_mark_ttl_ms = 1500,
    logs = 'quickfix', -- 'quickfix' | 'scratch'
  },
}
```

Planned migration notes (implemented in `lua/strdl/config.lua`, not in user
files):

- `config_version` is mandatory as `1` for this contract; an omitted field is
  treated as `1` with a non-modal note. Other versions are rejected before any
  subsystem starts.
- A legacy `runtime.engine.autoplay_gesture = true` is rejected: use `false` or
  `'prompt'` plus an explicit per-session grant. `'prompt'` may ask, but must
  never auto-grant.
- Legacy visual keys (`native_view`, `visual.native.*`, `visual.image.target`,
  `visual.targets`, `visual.sources`, `visual.default_source`, `visual.layout`,
  `visual.eval_inline`, `visual.image.backend`, `visual.inline.max_lines`,
  `show_header`, and all `visual.accessible.*` flags) are ignored with warnings.
  None is migrated into a removed renderer/layout setting (ADR-0041).
- Legacy `runtime.auto_eval_debounce_ms` maps to `runtime.eval.debounce_ms`;
  legacy `runtime.eval.max_entries` and `runtime.eval.history.max_entries` map
  to `runtime.history.max_entries`.
- Legacy `parser.name` maps to `parser.language`, `parser.filetypes` maps to
  root `extensions`, and `parser.install = 'auto'` maps to
  `parser.auto_install = true` (other values map to `false`).
- A legacy bare `gr` keymap is ignored; references use the Neovim 0.11 built-in
  `grr`.
- Unknown keys are warned about and dropped. They are never forwarded to
  `strudel-lsp-server` or the helper, and no telemetry is emitted about them.
- Project `.strdl/config.json` is data-only and validated;
  `snippets.trust_external` governs external snippet/sample roots reached
  through it, and explicit `setup()` still wins.
- Migration is in-memory only. No user or project file is rewritten.

---

## 4. Public Lua API

These are signatures only. Bodies are intentionally empty.

```lua
---@class strdl.EvalOpts
---@field scope? 'auto'|'buffer'|'node'|'line'|'selection' -- no-arg eval defaults to 'buffer'
---@field bufnr? integer -- explicit source buffer; defaults to the current buffer
---@field session? string -- defaults to 'default'
---@field override_safety? boolean

---@class strdl.HistoryOpts
---@field limit? integer -- clamped to runtime.history.max_entries (200)
---@field session? string
---@field include_code? boolean -- gated by debug.include_code

---@class strdl.VisualStatus
---@field enable boolean
---@field backend string|boolean -- visual.inline.image_backend
---@field session? string
---@field image table -- inline image state: enable, session, images, widgets, notices

-- Retired visual APIs (`show`, `stop`, `summary`, `snapshot`, `visibility`) take
-- optional legacy opts and only print guidance; they create no UI or files.

---@class strdl.SnippetPickOpts
---@field dirs? string[]
---@field filter? string
---@field action? 'new_buffer'|'insert_at_cursor'|'preview_only'
---@field prefer_telescope? boolean

local M = {}

---@param opts? strdl.Config
function M.setup(opts) end

-- No-arg eval defaults to scope = 'buffer' and the current bufnr.
---@param opts? strdl.EvalOpts
function M.eval(opts) end

function M.stop() end
function M.pause() end
function M.hush() end
function M.panic() end
function M.tempo(bpm) end
function M.mute(state) end
function M.start() end
function M.quit() end
function M.connect() end
function M.disconnect() end
function M.logs() end

-- Per-session autoplay grant; drives the protocol `consent` method.
function M.grant_autoplay() end

-- Returns advisory budgets plus bounded eval/frame/event/control counters,
-- duration sample counts, queue depths, and telemetry = false. The separate
-- local `make perf-advisory` tool records median/p95 timing from fakes; it is
-- not a required gate and does not change this API shape.
function M.perf() end

-- Returns a local JSON string with schema strdl/health_report/1. It contains
-- health data, perf counters, and versioned status/event schemas; M.health()
-- prints :checkhealth-style output.
function M.health_report() end

---@return table
function M.status() end

-- Read-only transport/clock introspection (ADR-0062). transport_info reads
-- through the existing helper `status` control method; transport() is the
-- cached synchronous snapshot for status lines. Unavailable fields are nil.
-- Schema: { version = 'strdl/transport-info/1', state, session, cps, time,
-- started, pattern }. No playback control or protocol method is added.
function M.transport_info(callback) end
---@return table
function M.transport() end

---@return string[] Experimental until P2; prefer status().session before then.
function M.sessions() end

function M.restart_lsp() end
function M.toggle_auto_eval() end
function M.set_save_eval(enabled) end
function M.toggle_save_eval() end
function M.save_eval_enabled() end

---@param opts? strdl.HistoryOpts
function M.history(opts) end

function M.info() end
function M.health() end

-- Visual namespace: image-only inline rendering; the show/stop/summary/
-- snapshot/visibility members are retired compatibility no-ops (ADR-0041).
M.visual = {}

---@param opts? table -- ignored legacy opts
function M.visual.show(opts) end

---@param opts? table -- ignored legacy opts
function M.visual.stop(opts) end

---@return strdl.VisualStatus
function M.visual.status() end

---@param opts? table -- ignored legacy opts
---@return table -- guidance text only
function M.visual.summary(opts) end

---@param opts? table -- ignored legacy opts
function M.visual.snapshot(opts) end

---@param opts? table -- ignored legacy opts
function M.visual.visibility(opts) end

-- Snippet namespace (WP6): strdl.snippets.pick(...), etc.
M.snippets = {}

---@param opts? strdl.SnippetPickOpts
function M.snippets.pick(opts) end

---@param opts? strdl.SnippetPickOpts
---@return table[]
function M.snippets.available(opts) end

---@param dirs string[]
function M.snippets.register_dirs(dirs) end

-- Insert or update the @strdl header. `values` skips prompts; cancellation is
-- reported through the callback as `{ changed = false, cancelled = true }`.
---@param opts? table Options: `bufnr` and optional `values`.
---@param callback? callback Completion callback called as `(err, result)`.
---@return boolean True when prompting or a direct apply was started.
function M.metadata(opts, callback) end

return M
```

`M.mute(state)` takes a boolean, and `nil` toggles the current mute state (used
by `:StrdlMute` and `<leader>sm`); `M.toggle_auto_eval()` flips the opt-in
auto-eval gate; `M.set_save_eval(bool)`, `M.toggle_save_eval()`, and
`M.save_eval_enabled()` control the opt-in save-triggered eval gate;
`M.history(opts)` returns at most 200 entries; `M.info()` returns the combined
session/LSP/parser/runtime/visual snapshot. `M.visual.status()` returns
`{ enable, backend, session, source, presentation, image }` for the inline
image path.
`M.visual.show/stop/summary/snapshot/visibility(opts)` are retired compatibility
no-ops: they print or return guidance and create no window, file, or text
summary. `M.snippets.pick(opts)` uses Telescope when available and otherwise the
fallback; `M.snippets.available(opts)` returns deterministic entries with
optional `@strdl` metadata and stable `snippet:` ids, including virtual rows
from the offline Strudel reference; `M.snippets.register_dirs(dirs)` adds
discovery roots. `M.samples('all:', opts)` lists trusted local files, network
sample maps, sample snippets and sample-tagged reference examples with stable
`sample:` ids; `M.samples('local:', opts)` keeps the files-only view and
`M.samples_available(opts)` lists only local files. All share that
picker/fallback contract. `M.workspace.setup/reload`, `accept_external` (aliased
as `trust`), `state`, `recents`, and `favorites` expose data-only project
config, session-scoped external trust, and bounded versioned state. Picker
actions never evaluate. `M.metadata(opts, callback)` inserts or updates the
bounded `// @strdl title|tags|description` header in one undo step; it reuses
the snippet parser dialect, omits empty optional keys, refuses unsafe or
non-Strudel buffers, cancels without mutation, and never evaluates.

Additional exported helpers not shown as stubs above: `M.muted()`,
`M.auto_eval_enabled()`, `M.info_lines(info)`, `M.show_info()`, `M.overview()`,
`M.dashboard()`, `M.set_visual(bool)`, `M.toggle_visual()`, `M.checkhealth()`,
`M.on_filetype(bufnr)`, `M.new_buffer()`, `M.mixer()`,
`M.mixer_toggle()`, `M.mixer_toggle_variant()`, `M.mixer_bus()`,
`M.bootstrap()`,
`M.export_wav/png/events(opts, cb)`,
and `M.configure_osc/midi(opts, cb)`. The enabled-by-default sidebar is the
`M.sidebar` namespace (`toggle`, `set_section`, `show_word`, `open`, `focus`,
`close`, `status`, `fallback_chain`); `fallback_chain(entry)` builds the
type-derived chain call used when a reference method has no example, and is
shared with the reference picker's insert action. Its section contract is in
[ADR-0043](adr/0043-tabbed-native-sidebar.md). `M.reference_pick(opts)` backs
`:StrdlReference` with the shared Telescope/fallback picker. Named sessions are
available through `M.session.list/get/start/quit/save/load`; `M.sessions()`
remains an experimental listing.

All five user autocommands are implemented in the deterministic core. Their
schemas are registered in `lua/strdl/events.lua`; every payload includes
`version = 'strdl/1'` and `event = <User name>`:

```lua
-- StrdlEvalPre:        { version, event, bufnr, range, scope, code, session,
--                        should_hush }
-- StrdlEvalPost:       { version, event, bufnr, range, scope, ok, latency_ms,
--                        session, error? }
-- StrdlRuntimeError:   { version, event, code, message, session, source,
--                        retryable? }
-- StrdlLog:            { version, event, level, message, session, time, data? }
-- StrdlStatusChanged:  { version, event, component, state, previous, session,
--                        provider, reason?, code?, attempt?, cause? }
```

`strdl.status()` uses `{ version, schema, component, state, session, provider,
consent, attached, evaluating, pending_eval, reconnecting, reconnect_attempts,
log_count, event_queue_depth, control_queue_depth, auto_eval, muted,
history_count, last_error?, handshake?, provider_status? }`. The same schema
is exported in `health_report()`.

Runtime reason values are `helper_exit`, `reconnect_attempt`, `reconnected`,
`reconnect_retry`, `reconnect_exhausted`, `handshake_failed`,
`protocol_version_mismatch`, `connect_failed`, `protocol_error`,
`consent_granted`, `consent_denied`, and `eval_rejected`. Each reason-bearing
status transition has a matching structured `StrdlLog` entry with the same
reason in `data.reason`;
protocol errors report code/message only and never include payload data. Safety
refusals (`parse_unsafe`) and consent denials (`autoplay_consent_required`) are
also structured entries in `StrdlLog` / the log buffer. They do **not**
introduce
new autocommands. `visual_image` is the only visual event delivered via
provider callbacks, not user autocommands. The helper still keeps the `native`
stream and visual control methods as a transport-only event pump; its
advertised capabilities are retained for protocol compatibility and do not
describe a renderer. No pattern text is rendered in Neovim.
`visual_image` is an additive event that carries a local PNG `path` for an
inline widget: `widget_type`, optional `seq`, and optional `width`, `height`,
and `source = 'canvas'`. The hidden page uses an offscreen real 2D canvas
before emission; `_scope` draws its waveform there from analyser samples rather
than from a retrievable painter. No pixel bytes enter `strdl/1`.
Rendering requires `visual.inline.image_backend = 'vim.ui.img'` and a working
renderer. `false`, a missing module, or a failed render gives one non-modal
notice and zero visuals — never text and never a window. See
[ADR-0041](adr/0041-image-only-inline-visuals.md).

---

## 5. Command registry and eval policy

Implemented commands are thin wrappers over the public Lua API, including
`:StrdlSnippets`, `:StrdlSamples`, and the optional `Telescope strdl snippets`
/`samples` entries. For a consolidated list of each command's role and necessity
assessment, see [`docs/COMMANDS.md`](COMMANDS.md); this section remains the
canonical surface contract.

```text
:StrdlEval [scope] [bufnr]          Evaluate auto|buffer|node|line|selection|mini in bufnr (default current).
:StrdlNew                           Open a new unnamed listed Strudel buffer with filetype strudel and a window-local :lcd to the Strudel Vault, ready for scaffold and mixer edits before :w.
:StrdlMetadata                      Insert or update the @strdl metadata header in the current buffer.
:StrdlMixer [preset|off|toggle] [static|sliders|toggle]
                                    Apply, refresh, toggle sliders/static or toggle/remove a global mixer of shared effect buses; evaluates the buffer (ADR-0094/0095, ADR-0102).
:StrdlMixerBus [effect]             Add a vetted effect bus wired to every track at 0.25 with dry compensation; no argument opens the fuzzy effect picker (ADR-0095).
:StrdlScaffold                      Insert the fixed song-structure scaffold with a studio mixer at the cursor in the current buffer.
:StrdlEnableAudio                   Grant per-session autoplay consent.
:StrdlEnableAudioCapture            Grant per-session hidden-page capture consent for audio device enumeration (ADR-0072).
:StrdlGo                            Enable visuals, start runtime, grant audio, evaluate the buffer.
:StrdlStop                          Stop the scheduler.
:StrdlPause                         Pause while preserving phase where supported.
:StrdlHush                          Clear named patterns and transforms.
:StrdlPanic                         Stop + hush + mute.
:StrdlTempo {bpm}                   Set tempo.
:StrdlMute                          Toggle mute.
:StrdlConnect                       Attach transport to the current runtime session.
:StrdlDisconnect                    Detach transport without killing the helper.
:StrdlStart                         Start helper + hidden Chromium to ready, without audio.
:StrdlQuit                          Stop, clear inline images, and kill helper + Chromium.
:StrdlVisual [on|off|toggle|hydra|hydra background]
                                   Toggle visuals or select opt-in Hydra inline/background.
:StrdlVisualStop [source]           Retired no-op; prints image-only guidance.
:StrdlVisualSummary                 Retired no-op; returns/prints guidance, not an event summary.
:StrdlVisualSnapshot [path]         Retired no-op; writes no PNG.
:StrdlSidebar [section|word]        Toggle the sidebar, switch a section tab (both focus it), or show a word popup.
:StrdlReference [filter]            Search reference entries with Telescope/fallback; <C-i> inserts an example or a generated chain call.
:StrdlExportWav [path] [k=v ...]    Export the active pattern to a local WAV with bounded render knobs.
:StrdlExportPng [path]              Export a draw/hydra PNG locally.
:StrdlExportEvents [path]           Export redacted structured events as JSONL.
:StrdlConfigureOsc on|off [host] [port]  Opt in/out of OSC output (off by default).
:StrdlConfigureMidi on|off          Opt in/out of WebMIDI access (off by default).
:StrdlMcpLookup <query> [k=v ...]   Read-only Strudel docs lookup via opt-in MCP client.
:StrdlMcpInspect <source>           Read-only structural parse via opt-in MCP client.
:StrdlMcpDoc <id|uri>                Read full Strudel guide/entity prose via opt-in MCP resources/read.
:StrdlPerf                          Show advisory eval/frame budgets and collected metrics.
:StrdlSnippets [filter]             Open the snippet picker.
:StrdlSamples [filter]              Open the local sample picker.
:StrdlLogs                          Open captured runtime logs/errors.
:StrdlRestartLsp                    Restart the language server.
:StrdlDiagnostics mute|unmute|toggle  Control diagnostic display.
:StrdlToggleAutoEval                Toggle opt-in auto-eval.
:StrdlToggleSaveEval                Toggle opt-in eval after saving a Strudel buffer.
:StrdlTutorial                      Open the offline command and shortcut cheatsheet.
:StrdlHistory                       Open eval history (bounded to 200).
:StrdlInfo                          Show session/LSP/parser/runtime/visual status.
:StrdlHealth                        Alias of :checkhealth strdl.
:StrdlBootstrap                     Confirm once, then install missing pinned LSP, parser and helper npm dependencies (opt-in, network).
:StrdlInstallRuntime                Confirm, then install the hidden-runtime helper npm dependencies in the plugin directory; run once before audio, :StrdlGo or visuals unless a build hook did it (opt-in, network).
:Strdl                              Show command/API overview.
```

Command-to-API mapping (WP5/WP6 deterministic core):

| Command | API call |
| --- | --- |
| `:StrdlEval [scope] [bufnr]` | `strdl.eval({ scope = scope or 'buffer', bufnr = bufnr or vim.api.nvim_get_current_buf() })`; `mini` uses `strdl.eval.mini_range` |
| `:StrdlNew` | `strdl.new_buffer()` |
| `:StrdlMetadata` | `strdl.metadata()` |
| `:StrdlMixer [preset\|off\|toggle] [static\|sliders\|toggle]` | `strdl.mixer(name, variant)`, `strdl.mixer_toggle()`, or `strdl.mixer_toggle_variant(name)` for `<preset> toggle`, then `strdl.eval({ scope = 'buffer', bufnr = current })`; `<leader>sP` calls `strdl.mixer_toggle()` |
| `:StrdlMixerBus [effect]` | `strdl.mixer_bus(effect)` |
| `:StrdlScaffold` | `strdl.scaffold()` |
| `:StrdlEnableAudio` | `strdl.grant_autoplay()` |
| `:StrdlEnableAudioCapture` | `strdl.grant_audio_capture()` (ADR-0072) |
| `:StrdlGo` | `strdl.go()` (visuals on, then `start()` → `grant_autoplay()` → `eval({ scope = 'buffer', bufnr = current })`) |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | `strdl.stop()` / `strdl.pause()` / `strdl.hush()` / `strdl.panic()` |
| `:StrdlTempo {bpm}` / `:StrdlMute` | `strdl.tempo(bpm)` / `strdl.mute(nil)` (nil toggles) |
| `:StrdlStart` / `:StrdlQuit` | `strdl.start()` / `strdl.quit()` |
| `:StrdlConnect` / `:StrdlDisconnect` | `strdl.connect()` / `strdl.disconnect()` |
| `:StrdlVisual [on\|off\|toggle]` | `strdl.set_visual(true)` / `strdl.set_visual(false)` / `strdl.toggle_visual()` |
| `:StrdlVisual hydra [background]` | `strdl.set_visual_source({ source = 'hydra', presentation = 'background' })` |
| `:StrdlVisualStop [source]` | `strdl.visual.stop(opts)` (retired no-op) |
| `:StrdlVisualSummary` | `strdl.visual.summary({})` (retired no-op; guidance text) |
| `:StrdlVisualSnapshot [path]` | `strdl.visual.snapshot(opts)` (retired no-op; no file written) |
| `:StrdlExportWav [path] [k=v ...]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | `strdl.export_wav({ path, cps?, begin?, end?, sample_rate? })` / `strdl.export_png({ path })` / `strdl.export_events({ path })` |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | `strdl.configure_osc({ enable, host?, port? })` / `strdl.configure_midi({ enable })` |
| `:StrdlMcpLookup <query> [k=v ...]` / `:StrdlMcpInspect <source>` / `:StrdlMcpDoc <id\|uri>` | `strdl.mcp_lookup(opts, callback)` / `strdl.mcp_inspect(opts, callback)` / `strdl.mcp_doc(id_or_uri, callback)`; read-only, off by default (ADR-0064) |
| `:StrdlPerf` | `strdl.perf()` |
| `:StrdlSnippets [filter]` | `strdl.snippets.pick({ filter = filter })` |
| `:StrdlSamples [filter]` | `strdl.samples('local:', { filter = filter })` |
| `:StrdlVoices [insert|swap|preview] [filter]` | `strdl.voices({ args = args })`; offline name-only catalogue, cursor-derived default action, `<Tab>` cycles (ADR-0103) |
| `:StrdlLogs` / `:StrdlRestartLsp` | `strdl.logs()` / `strdl.restart_lsp()` |
| `:StrdlDiagnostics mute|unmute|toggle` | `strdl.diagnostics(action)` |
| `:StrdlToggleAutoEval` / `:StrdlToggleSaveEval` / `:StrdlHistory` | `strdl.toggle_auto_eval()` / `strdl.toggle_save_eval()` / `strdl.history({})` |
| `:StrdlTutorial` / bare `:Strdl` | offline command and shortcut cheatsheet / `strdl.info()` plus overview |
| `:StrdlHealth` | `strdl.health()`; identical to `:checkhealth strdl` |
| `:StrdlBootstrap` | `strdl.bootstrap()`; opt-in install, never automatic |
| `:StrdlSlider` | `strdl.toggle_slider()`, `strdl.set_slider()`; live slider controls |
| `:StrdlInstallRuntime` | `strdl.install_runtime()`; opt-in helper npm install, never automatic |

Implemented keymaps (leader-scoped; Neovim 0.11 built-ins are left alone). The
command mappings are buffer-local and own their keys in a Strudel buffer,
overriding conflicting global and buffer-local mappings there; opt-in text
objects keep their own non-clobbering policy:

| Mode | Mapping | Route |
| --- | --- | --- |
| Normal/Visual | `<leader>se` | `strdl.eval({ scope = 'auto', bufnr = vim.api.nvim_get_current_buf() })`; Visual passes `scope = 'selection'` |
| Normal | `<leader>sE` | `strdl.eval({ scope = 'buffer', bufnr = vim.api.nvim_get_current_buf() })` |
| Normal | `<leader>sS` | `strdl.stop()` |
| Normal | `<leader>sH` | `strdl.panic()` |
| Normal | `<leader>st` | Prefill `:StrdlTempo` from a buffer BPM mapping; never evaluates |
| Normal | `<leader>sm` | `strdl.mute(nil)` |
| Normal | `<leader>sd` | `strdl.diagnostics('toggle')` |
| Normal | `<leader>sa` | `strdl.toggle_auto_eval()` |
| Normal | `<leader>ss` | `strdl.start({}, callback)` then `strdl.grant_autoplay(callback)` |
| Normal | `<leader>sl` | `strdl.start({}, callback)` then `strdl.grant_autoplay(callback)` then `strdl.set_visual(true)` |
| Normal | `<leader>sg` | `strdl.go()` — visuals on, start, audio consent, buffer eval; owns the key in a Strudel buffer |
| Normal | `<leader>sv` | `strdl.toggle_visual()` (toggles inline image frames) |
| Normal | `<leader>sn` | `strdl.snippets.pick({ bufnr = <current> })` |
| Normal | `<leader>sM` | `strdl.metadata()` — add or update the `@strdl` header; owns the key in a Strudel buffer |
| Normal | `<leader>sC` | `strdl.scaffold()` — insert the fixed song scaffold; owns the key in a Strudel buffer |
| Normal | `<leader>sb` | `strdl.sidebar.open()` then `strdl.sidebar.focus()` — open the sidebar, or refresh it when already open, and move the cursor into it |
| Normal (capability-gated) | `K`, `gd` | Standard LSP hover and definition mappings added by the plugin |
| Normal (capability-gated) | `<leader>sh`, `<leader>si`, `<leader>sr`, `<leader>sc` | Hover, signature help, rename, code action (aliases) |
| Normal (capability-gated) | `<leader>sy`, `<leader>sY`, `<leader>sx`, `<leader>sF` | Document/workspace symbols, document highlight, format |
| Normal (capability-gated) | `<leader>sci`, `<leader>sco` | Incoming/outgoing calls |
| Normal | `grr`, `grn`, `gra`, `gO` | Neovim 0.11 built-in LSP references, rename, code action, document symbols; no bare `gr` mapping |

`:StrdlStart` starts the helper-owned hidden Chromium session for the default
`headless` provider and waits for `hello` plus `ready`; real hidden-Chromium
startup remains an opt-in verification. A visible-browser attach flow would only
be available as an explicitly configured advanced mode and is not part of the
initial contract.

Implemented evaluation contract and policy (WP5 deterministic core):

- No-arg `strdl.eval()` and `:StrdlEval` default to `scope = 'buffer'`, the
  current `bufnr`, the canonical whole-document path, and `should_hush = true`.
  `:StrdlEval [scope] [bufnr]` accepts explicit targets.
- `scope = 'mini'` targets one `mini_step`, `mini_subsequence` or
  `mini_euclidean` node through `strdl.eval.mini_range({ bufnr, kind, index,
  row, col })` (ADR-0061). It is opt-in, read-only, uses no new query file, and
  refuses with `mini_invalid` for a malformed selector or `mini_unavailable`
  for an absent node instead of falling back to line eval. The fragment
  `should_hush = false` policy is unchanged.
- `<leader>se` is the opt-in `auto` scope: it resolves the visual selection,
  otherwise the smallest meaningful node, otherwise the line. It composes
  top-level declarations/imports and uses `should_hush = false`.
- `auto_eval_mode = 'refresh_only'` (default) may refresh already-running
  output, but **cannot start a set** in either mode. A skipped start emits a
  non-modal notice plus a structured log entry, never a modal prompt. Manual
  eval honors `runtime.eval.autostart`. Save-triggered eval is separate and on
  by default (`runtime.eval.on_save`): it runs whole-buffer eval with manual
  semantics after `BufWritePost` on Strudel files, so consented playback updates
  on save. Once that eval settles, the sidebar is refreshed the same way
  pressing `R` inside it is.
- `in_flight = 'latest'` is the only v1 value: eval requests coalesce, newest
  wins, and evals are never concurrent. Control requests are serialized
  separately (section 7).
- Auto-eval is cancelled on `BufLeave`, `FocusLost`, `stop`, `panic`, `quit`,
  `disconnect`, and eval error. No pending timer or request survives those
  events.
- History is bounded at `runtime.history.max_entries = 200`; older entries are
  dropped rather than paged from disk. `debug.include_code` must be explicitly
  enabled to expose code in `strdl.history()`.
- The `should_hush` policy is preserved: buffer replacement `true`, fragments
  `false`. If fragment composition is unsafe, evaluation falls back to the whole
  buffer with a non-modal warning and a structured refusal log.
- Every attempt is checked for parse errors and `max_code_bytes` unless
  explicitly overridden, then recorded in history and reported through versioned
  `StrdlEvalPre` / `StrdlEvalPost`. The 16 ms budget is exposed by
  `runtime.performance`, not enforced as a measured gate in WP5.
- Safety refusals and consent denials are structured log entries, not new
  autocommands or modal dialogs. Evaluation never mutates the source buffer.

---

## 6. Runtime provider interface (WP3 core implemented)

The provider contract is asynchronous. Methods must not block Neovim, and
callbacks are invoked with `err` first. Provider methods are plain functions
that receive their arguments followed by a callback; there is no `self`. The
only visual callback is `visual_image`; the helper's remaining visual methods
are a transport-only event pump (ADR-0041). Export and I/O methods are explicit
opt-ins.

```lua
---@class strdl.RuntimeCallbacks
---@field on_status fun(status: table)
---@field on_log fun(entry: table)
---@field on_error fun(entry: table)
---@field on_visual_image fun(image: strdl.VisualImage)

---@class strdl.EvalMeta
---@field bufnr integer -- explicit source buffer; no hidden synced buffer
---@field scope 'buffer'|'node'|'line'|'selection'
---@field autostart boolean -- false for refresh_only auto-eval
---@field should_hush boolean
---@field source_range { start_row: integer, start_col: integer, end_row: integer, end_col: integer }
---@field fragment_context 'none'|'definitions'|'full'
---@field session? string

---@class strdl.EvalResult
---@field ok boolean
---@field latency_ms number
---@field eval_error? string
---@field resolved_scope 'buffer'|'fragment'
---@field skipped? boolean -- refresh_only refused to start a set
---@field reason? string

---@class strdl.VisualImage
---@field widget_type string -- graphics call that produced the frame
---@field path string -- local bounded PNG path; no pixel bytes in strdl/1
---@field seq? integer
---@field width? integer
---@field height? integer
---@field source? 'canvas' -- real @strudel/draw offscreen canvas
---@field session? string

---@class strdl.Provider
---@field name string
---@field hello fun(cb: fun(err: string|nil, info: table|nil)): nil
---@field consent fun(opts: table, cb: fun(err: string|nil, result: table|nil)): nil
---@field connect fun(opts: table, cb: fun(err: string|nil, result: table|nil)): nil
---@field disconnect fun(cb?: fun(err: string|nil, result: table|nil)): nil
---@field subscribe_events fun(cb: fun(event: table)): fun(): nil
---@field evaluate fun(code: string, meta: strdl.EvalMeta, cb: fun(err: string|nil, result: strdl.EvalResult|nil)): nil
---@field stop fun(cb?: fun(err: string|nil)): nil
---@field pause fun(cb?: fun(err: string|nil)): nil
---@field hush fun(cb?: fun(err: string|nil)): nil
---@field tempo fun(bpm: number, cb?: fun(err: string|nil)): nil
---@field mute fun(state: boolean, cb?: fun(err: string|nil)): nil
---@field logs fun(cb: fun(err: string|nil, entries: table[])): nil
---@field ['export.wav'] fun(opts: table, cb: fun(err: string|nil, result: table|nil)): nil
---@field ['export.png'] fun(opts: table, cb: fun(err: string|nil, result: table|nil)): nil
---@field ['export.events'] fun(opts: table, cb: fun(err: string|nil, result: table|nil)): nil
---@field ['osc.configure'] fun(opts: table, cb?: fun(err: string|nil)): nil
---@field ['midi.configure'] fun(opts: table, cb?: fun(err: string|nil)): nil
---@field quit fun(cb?: fun(err: string|nil, result: table|nil)): nil
---@field status fun(): table
```

The core subset is `hello`, `consent`, `connect`, `disconnect`, `evaluate`,
`stop`, `pause`, `hush`, `tempo`, `mute`, `logs`, `subscribe_events`, `quit`,
and `status`, with bounded reconnect/backoff and helper-side reattach. The
helper also retains `configure_visual`, `start_visual`, `stop_visual`,
`visual.visibility` /`visual_visibility`, `visual_status`, and `visual.snapshot`
internally for the native event pump and export support; they are not a
user-facing visual surface (ADR-0041). `export.wav`, `export.png`,
`export.events`, `osc.configure`, and `midi.configure` remain explicit
default-off gates.

Planned `meta` examples:

```lua
-- Whole-buffer evaluation: canonical path, explicit bufnr, explicit command.
{
  bufnr = 12,
  scope = 'buffer',
  autostart = true,
  should_hush = true,
  source_range = { start_row = 0, start_col = 0, end_row = 24, end_col = 0 },
  fragment_context = 'definitions',
  session = 'default',
}

-- Explicit fragment under refresh_only auto-eval: refresh only, do not start a set.
{
  bufnr = 12,
  scope = 'node',
  autostart = false,
  should_hush = false,
  source_range = { start_row = 8, start_col = 0, end_row = 8, end_col = 42 },
  fragment_context = 'definitions',
  session = 'default',
}
```

Event callback contract:

- Event objects are plain Lua tables with a `type` field.
- User-visible types: `status`, `log`, `eval_error`, `eval_post`, and
  `visual_image`. The helper may also emit internal `pattern_events`,
  `visual_status`, and `visual_visibility` on the transport-only native stream;
  no text is rendered from them.
- `subscribe_events()` returns an unsubscribe function. It is the event fanout
  used by the session; `connect()` only attaches the transport.
- `visual_image` carries a `strdl.VisualImage`; `seq` gaps mean a frame was
  dropped by transport backpressure.
- No frame queue or window visibility state exists in the Lua visual layer;
  images are placed only when a renderer is available.
- No reverse echo into buffers: the helper never writes evaluated code back to
  Neovim. There is no hidden synced buffer and no `get_code` /`set_code` mirror
  path; `meta.bufnr` identifies the authoritative source buffer.
- `configure_visual`, `start_visual`, `stop_visual`, and `visual.visibility`
  (alias `visual_visibility`) drive the hidden engine's transport-only event
  pump; they do not open a window or render text (ADR-0041).

---

## 7. Node helper JSON-lines protocol (WP3 core implemented)

Transport: one JSON object per line on stdin/stdout. stderr is reserved for
human-readable diagnostics only. Every envelope carries `version = 'strdl/1'`.
Request IDs are monotonic integers and are echoed in responses. Events have no
`id`. No telemetry is emitted.

Request envelope:

```json
{"version":"strdl/1","id":1,"method":"hello","params":{}}
```

Success envelope:

```json
{"version":"strdl/1","id":1,"ok":true,"result":{"helper_version":"<resolved>","protocol_version":"strdl/1","strudel_packages":{"@strudel/web":"<resolved>","@strudel/repl":"<resolved>","@strudel/draw":"<resolved>"},"chromium_version":"<resolved>","capabilities":{"visual_sources":["draw","hydra","native"],"layouts":["float","split","buffer","focus"],"osc":false,"midi":false,"export":[]}}}
```

`visual_sources` and `layouts` are retained in the handshake for compatibility
with the helper's transport-only native pump. They do **not** advertise any
renderer, window, or layout in Neovim; ADR-0041 removed those surfaces.

Error envelope:

```json
{"version":"strdl/1","id":2,"ok":false,"error":{"code":"autoplay_consent_required","message":"Explicit autoplay consent is required before a user gesture.","retryable":true}}
```

Event envelope:

```json
{"version":"strdl/1","event":"status","params":{"state":"ready","provider":"headless","session":"default"}}
```

Handshake and consent:

- The first request on every connection must be `hello`. The headless provider
  sends `{ engine, io }`; the helper applies validated audio and I/O settings
  and returns `helper_version`, `protocol_version`, `strudel_packages`,
  `chromium_version`, `capabilities`, and `audio`. Placeholder `<resolved>`
  values above are discovered at handshake time from local package metadata and
  the configured/discovered Chromium executable; they are not asserted by this
  design. Unresolvable values remain `unavailable` /`unknown` and health warns
  rather than inventing them. `audio.applied` and `audio.ignored` mirror the
  knobs accepted for the reported `@strudel/web` version; a version below 1.3.0
  or an unresolvable version leaves the engine config unchanged and emits an
  `audio_knobs_ignored` warning. `capabilities.export` lists only locally
  enabled kinds, and `capabilities.osc` /`capabilities.midi` reflect explicit
  opt-in. `connect` repeats the same configuration so a reattached helper agrees
  with the client. After a successful start, `:checkhealth strdl` prints all
  five handshake fields with capability values and `health_report()` includes
  them alongside perf counters and versioned status/event schemas.
- `protocol_version` must equal `strdl/1`; otherwise the helper returns
  `protocol_version_mismatch` and the connection is not used. Protocol errors
  surface a code/message with a reason in status and logs; envelope payload data
  is never copied into them.
- `connect` only attaches the transport and no longer carries an
  `autoplay_consent` flag. It never performs a gesture.
- Gesture-dependent requests require a successful `consent` with
  `{ "autoplay": true }` in the same session. This is driven by
  `:StrdlEnableAudio` / `strdl.grant_autoplay()`.
  `runtime.engine.autoplay_gesture = false` never grants; `'prompt'` may ask but
  never auto-grants. Consent is per session and is never persisted.

Methods:

| Method | Params | Result |
| --- | --- | --- |
| `hello` | `{ engine?, io? }` | `{ helper_version, protocol_version, strudel_packages, chromium_version, capabilities, audio }` |
| `consent` | `{ autoplay }` | `{ granted, scope = 'session' }` |
| `connect` | `{ provider, engine?, io? }` | `{ state, provider, engine }` |
| `disconnect` | `{}` | `{ state }` |
| `evaluate` | `{ code, meta }` | `{ ok, eval_error?, latency_ms, skipped?, reason? }` |
| `stop` | `{}` | `{}` |
| `pause` | `{}` | `{}` |
| `hush` | `{}` | `{}` |
| `tempo` | `{ bpm }` | `{}` |
| `mute` | `{ state }` | `{}` |
| `logs` | `{}` | `{ entries }` |
| `quit` | `{}` | `{ state = 'absent' }` |
| `configure_visual` (internal pump) | `{ fps, max_frame_bytes }` | `{ applied }` |
| `start_visual` (internal pump) | `{ source, view?, fps?, window?, layout?, bufnr? }` | `{ stream_id, window }` |
| `stop_visual` (internal pump) | `{ stream_id?, source? }` | `{ stopped }` |
| `visual.visibility` (alias `visual_visibility`, internal) | `{ source, visible, window }` | `{ visible }` |
| `visual_status` (internal) | `{}` | `{ streams }` |
| `visual.snapshot` (export support only) | `{ path?, source?, window? }` | `{ path, bytes }` |
| `export.wav` | `{ path, session? }` | `{ path, bytes }` |
| `export.png` | `{ path, source, window? }` | `{ path, bytes }` |
| `export.events` | `{ path, session? }` | `{ path, count }` |
| `audio.preview` | `{ path }` | `{ path, bytes, duration_ms? }` |
| `osc.configure` | `{ enable?, host?, port? }` | `{ applied }` |
| `midi.configure` | `{ enable? }` | `{ applied }` |
| `status` | `{}` | `{ state, provider, session, engine, consent }` |

The helper implements `hello`, `consent`, `connect`, `disconnect`, `evaluate`,
`stop`, `pause`, `hush`, `tempo`, `mute`, `logs`, `status`, and `quit`, plus
bounded reconnect after unexpected exit and helper-side reattach after
disconnect. The visual rows above are transport/export internals, not a
user-facing renderer (ADR-0041). Export and I/O rows are explicit default-off
gates.

Error codes (lower snake_case strings; visual frame and I/O codes are
implemented):

| Code | Meaning |
| --- | --- |
| `protocol_version_mismatch` | `hello` reported a version other than `strdl/1`. |
| `hello_required` | The first request on a connection was not `hello`. |
| `invalid_params` | A required parameter was missing or invalid. |
| `engine_not_connected` | An engine method was called before `connect`. |
| `browser_unavailable` | Hidden Chromium could not be launched. |
| `engine_unavailable` | The hidden Strudel page could not be loaded. |
| `eval_superseded` | A newer evaluation replaced this request under `in_flight = 'latest'`. |
| `autoplay_consent_required` | A gesture-dependent request arrived without per-session consent. |
| `parse_unsafe` | Code/fragment composition failed a parse or size safety check. |
| `frame_invalid` | A frame/event batch failed schema or PNG structure/CRC validation; the payload is discarded. |
| `invalid_view` | A visual view is not in the active WP4 source/view subset; the payload is discarded. |
| `frame_oversize` | A captured frame exceeded `max_frame_bytes`; the payload is discarded. |
| `method_not_found` | Unknown method name. |
| `io_disabled` | The requested export kind or I/O output is disabled by `runtime.io`. |
| `path_outside_export_dir` | A requested export path escaped `runtime.io.export.dir`. |
| `invalid_export` | The engine returned no usable audio or PNG bytes. |
| `audio_reinit_failed` | Audio could not be reinitialized after WAV rendering. |
| `io_unavailable` | The helper has no WebSocket client or WebMIDI backend available. |
| `eval_error` | Strudel evaluation reported an error. |

Concrete request examples:

```json
{"version":"strdl/1","id":3,"method":"evaluate","params":{"code":"note(\"bd sd\")\n","meta":{"bufnr":12,"scope":"buffer","autostart":true,"should_hush":true,"source_range":{"start_row":0,"start_col":0,"end_row":1,"end_col":0},"fragment_context":"definitions","session":"default"}}}
```

```json
{"version":"strdl/1","id":4,"method":"configure_visual","params":{"fps":15,"max_frame_bytes":1048576}}
```

The helper still accepts `start_visual` with `source = 'native'` as a transport
pump; it carries no window or layout semantics and no text is rendered from it:

```json
{"version":"strdl/1","id":5,"method":"start_visual","params":{"source":"native","view":"steps","fps":15,"layout":"buffer"}}
```

```json
{"version":"strdl/1","id":6,"method":"consent","params":{"autoplay":true}}
```

PNG export is a separate, explicit local export path (`:StrdlExportPng`), not a
visual snapshot; it remains governed by `runtime.io.export.png`.

The following WP11 examples are explicit requests; exports write only within the
configured local export directory, checked both on the normalized path and after
resolving symlinks in the nearest existing ancestor, and OSC/MIDI stay
disconnected unless enabled.

```json
{"version":"strdl/1","id":9,"method":"export.events","params":{"path":".strdl/export/events.jsonl","session":"default"}}
```

```json
{"version":"strdl/1","id":11,"method":"slider.set","params":{"id":"slider_buf_26","value":0.6}}
```

```json
{"version":"strdl/1","id":10,"method":"osc.configure","params":{"enable":true,"host":"127.0.0.1","port":8080}}
```

Concrete success examples:

```json
{"version":"strdl/1","id":3,"ok":true,"result":{"ok":true,"latency_ms":18}}
```

```json
{"version":"strdl/1","id":4,"ok":true,"result":{"applied":{"fps":15,"max_frame_bytes":1048576}}}
```

```json
{"version":"strdl/1","id":5,"ok":true,"result":{"stream_id":"native-1","window":"strdl://visual/native"}}
```

```json
{"version":"strdl/1","id":6,"ok":true,"result":{"granted":true,"scope":"session"}}
```

```json
{"version":"strdl/1","id":10,"ok":true,"result":{"applied":{"enable":true,"host":"127.0.0.1","port":8080}}}
```

Concrete error examples:

```json
{"version":"strdl/1","id":11,"ok":false,"error":{"code":"protocol_version_mismatch","message":"Expected strdl/1.","retryable":false}}
```

```json
{"version":"strdl/1","id":12,"ok":false,"error":{"code":"parse_unsafe","message":"Fragment composition was rejected.","retryable":false}}
```

```json
{"version":"strdl/1","id":13,"ok":false,"error":{"code":"frame_oversize","message":"Frame exceeded max_frame_bytes.","retryable":true}}
```

Inline image event carrying a local PNG path (no pixel bytes, no window):

```json
{"version":"strdl/1","event":"visual_image","params":{"path":"/tmp/strdl-inline-1234-_pianoroll.png","widget_type":"_pianoroll","seq":42,"width":1280,"height":720,"source":"canvas","session":"default"}}
```

Log/error/status events:

```json
{"version":"strdl/1","event":"log","params":{"level":"info","message":"pattern loaded","data":null,"session":"default"}}
```

```json
{"version":"strdl/1","event":"eval_error","params":{"message":"Unexpected token","code":"eval_error","session":"default"}}
```

Request ordering and backpressure:

- **Strict control-request serialization:** one control request at a time —
  `hello`, `consent`, `connect`, `disconnect`, `stop`, `pause`, `hush`, `tempo`,
  `mute`, the internal visual pump methods (`configure_visual`, `start_visual`,
  `stop_visual`, `visual.visibility`), `visual.snapshot` for export, `export.*`,
  `osc.configure`, `midi.configure`. Later control requests queue in order; none
  are dropped.
- **Latest-only eval coalescing:** `evaluate` is not queued behind older evals.
  Only the newest pending eval is kept, evals never run concurrently, and
  `runtime.eval.in_flight = 'latest'` is the only v1 value.
- **Backpressure:** inline image emission is rate-limited and bounded by helper
  byte/dimension/widget caps; monotonic `seq` gaps make drops visible.
  `runtime.performance.frame_budget_ms = 4` remains an advisory metric, not a
  text-renderer budget.
- **No reverse echo into buffers:** there are no `get_code` /`set_code` protocol
  methods in v1. Neovim buffers are authoritative; `evaluate` receives explicit
  code plus `meta.bufnr`; the helper never writes code back into buffers.
- The helper rejects unknown methods with `method_not_found`, oversized frames
  with `frame_oversize`, and gesture-dependent evaluation without consent with
  `autoplay_consent_required`. Composition safety is checked by the Lua eval
  layer (`parse_unsafe`), not by the helper; see section 5.

---

## 8. Planned headless engine evaluation details

The helper would own a hidden/headless Chromium instance and bootstrap Strudel
inside it through `@strudel/web` or `@strudel/repl`, with Web Audio via
superdough. No visible browser window is required.

Planned page bootstrap responsibilities:

```js
// Sketch only; not implemented.
// The helper loads a local hidden page that imports @strudel/web or @strudel/repl,
// initializes Web Audio (superdough), and exposes a small mirror bridge.
window.strudelMirror = {
  // Planned wrapper around the @strudel/web evaluate() entry point.
  async evaluate() {},

  // Planned low-level path used for fragments/composed code.
  repl: {
    async evaluate(code, autostart, shouldHush) {},
    state: { evalError: null },
  },
};
```

Evaluation should pass code and options as structured `page.evaluate` arguments,
using `JSON.stringify` /serialized payloads rather than interpolating user code
into generated JavaScript. The planned dispatch is:

```js
// Sketch only; not implemented.
await page.evaluate(async (payload) => {
  const { code, meta } = payload;

  if (meta.scope === 'buffer' && typeof window.strudelMirror?.evaluate === 'function') {
    // Planned canonical whole-document path through @strudel/web evaluate().
    await window.strudelMirror.evaluate();
  } else {
    // Planned explicit-code path for fragments.
    await window.strudelMirror.repl.evaluate(code, meta.autostart, meta.should_hush);
  }

  return {
    ok: true,
    eval_error: window.strudelMirror?.repl?.state?.evalError ?? null,
  };
}, { code, meta });
```

Additional planned details:

- Always go through the page’s configured Strudel transpiler/eval path. The
  plugin and helper must not call raw `Function()` on user code.
- `should_hush = true` is planned for whole-buffer replacement;
  `should_hush = false` is planned for fragments so named `$:` patterns are not
  wiped.
- Log capture is implemented from structured `strudel.log` DOM custom events,
  bridged into the helper through an exposed page binding installed before
  navigation. Refusals and consent denials are structured log entries rather
  than new autocommands.
- Canvas capture is planned through `canvas.toDataURL('image/png')` for
  `@strudel/draw` and Hydra/WebGL canvases, with CDP `Page.captureScreenshot` as
  an alternative fallback.
- Before emission, data URLs are normalized to
  `{ encoding: 'base64-png', data, bytes, width, height, window }`, checked
  against `max_frame_bytes` (`frame_oversize` on failure), and throttled to the
  configured `fps`.
- Pattern events are planned from scheduler callbacks/haps exposed by the pinned
  `@strudel` packages, normalized to
  `{ onset, duration, value, note, velocity, label, cycle }`, and batched per
  frame tick. The exact callback hook must be validated against the pinned
  package versions during implementation.
- Autoplay remains gated: with `runtime.engine.autoplay_gesture = false`
  (default), the helper never performs a gesture workaround. `'prompt'` only
  asks. A gesture requires a successful `consent` request in the current session
  originating from `:StrdlEnableAudio` / `strdl.grant_autoplay()`; otherwise
  gesture-dependent `evaluate` requests with `meta.autostart = true` fail with
  `autoplay_consent_required`. `connect` never checks consent or performs a
  gesture.

---

## 9. Visual contract: image-only inline (ADR-0041)

### 9.1 Events and widget detection

There are no source selectors, view registries, managed windows, layouts, or
`strdl-visual` buffers. The only visual event is `visual_image`, carrying a
local
PNG path, `widget_type`, optional `seq`, `width`, `height`, and `source =
'canvas'`. The hidden page calls the pinned `@strudel/draw` painters on real
offscreen canvases and draws `_scope` waveforms from bounded analyser samples
with the pure geometry helper; no pixel bytes cross `strdl/1`.

`StrdlEvalPost` detects these graphics calls in the evaluated code and anchors
one image per detected call below its source row: `_pianoroll`, `_punchcard`,
`_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, and the plugin-specific
`_animate`. Other code produces no visual. `editor.runtime_visual` is the
image-only inline switch.

The helper keeps its `native` source and visual control methods as a
transport-only event pump that drives `visual_image` emission. Its handshake
still advertises `visual_sources` and `layouts` for compatibility, but those
fields describe no renderer, window, or layout in Neovim. No pattern text is
rendered from any helper event.

### 9.2 Rendering and failure behavior

Configuration (part of the section 3 defaults):

```lua
visual = {
  enable = false, -- :StrdlVisual on|off|toggle controls the session
  inline = { image_backend = 'vim.ui.img' },
  image = { fps = 12, max_frame_bytes = 1048576 },
  source_highlight = { enable = true, highlight = 'StrdlVisualSource', max_entries = 256, fps = 30 },
}
```

- Visuals are off by default so `:StrdlEval` is audio-only until
  `:StrdlVisual on` (or `:StrdlVisual` to toggle) enables frames;
  `:StrdlVisual off` disables them and clears images.
- `vim.ui.img` is the only backend. It is not installed by the plugin; health
  reports its availability and terminal setup guidance.
- A successful render places the PNG inline under the source row without
  mutating the composition buffer and without opening a window.
- If the backend is disabled, missing, unsupported, or a render fails, the
  plugin emits one non-modal notice per session and renders zero visuals.
  There is no ASCII/text, external-plugin, ueberzugpp, or window fallback, and
  audio evaluation is unaffected.
- Placements are cleared on stop, disconnect, `:StrdlQuit`, and `VimLeavePre`;
  there are no windows or buffers to clean up.

### 9.3 Visual user surface and retired aliases

`:StrdlVisual on|off|toggle` enables, disables, or toggles inline image frames;
evaluation is audio-only while visuals are off, and disabling clears images.
`:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` remain as
compatibility no-ops that print guidance.
`strdl.visual.show/stop/summary/snapshot/visibility` are retired the same way;
`strdl.set_visual(bool)` and `strdl.toggle_visual()` drive the facade, and
`strdl.visual.status()` reports `{ enable, backend, session, image }`. PNG
export remains a separate explicit path (`:StrdlExportPng` under
`runtime.io.export.png`), not a visual snapshot.

---

## 10. Telescope extension, fallback parity and picker contract

Telescope is optional. `:StrdlSnippets` and `:StrdlSamples` check for Telescope
and fall back to `vim.ui.select` when it is absent. Picking never
auto-evaluates, in either path. `strdl.snippets.available(opts)` and
`strdl.samples.available(opts)` supply entries for both paths;
`strdl.snippets.register_dirs(dirs)` adds trusted directories to discovery.

Implemented extension shape:

```lua
-- lua/telescope/_extensions/strdl.lua
local ok, telescope = pcall(require, 'telescope')
if not ok then
  return {}
end
return telescope.register_extension(require('strdl.telescope').extension())

-- lua/strdl/telescope.lua
M.extension() -- returns { setup, exports.snippets, exports.samples }
M.register(ext_opts) -- registers that spec with Telescope when available
M.load() -- calls telescope.load_extension('strdl')
M.pick(opts) -- builds the picker, or delegates to snippets.fallback_pick
```

The picker uses `snippets.available()` for entries, `snippets.preview_lines()`
for preview content, and `snippets.load()` for all three actions. Preview
buffers use the configured `filetype` (`strudel` by default). Telescope is never
a hard dependency; without it, only the fallback path runs.

Actions and parity (Telescope and fallback expose the same three actions):

| Action | Telescope key / method | Fallback key / method | Behavior |
| --- | --- | --- | --- |
| `new_buffer` (default) | `<CR>` / `actions.select_default` + `strdl.snippets.load(entry, { action = 'new_buffer' })` | Entry chooser `<CR>`, then action chooser `1`/`<CR>` + same `strdl.snippets.load` call | Open the snippet path in a new buffer with filetype `strudel`. |
| `insert_at_cursor` | `<C-i>` (insert mode) / `strdl.snippets.load(entry, { action = 'insert_at_cursor' })` | Action chooser `2` + same `strdl.snippets.load` call | Insert snippet lines into the calling buffer in one undo step. |
| `preview_only` | `<C-p>` (insert mode) / `strdl.snippets.load(entry, { action = 'preview_only' })` | Action chooser `3` + same `strdl.snippets.load` call | Leave buffers unchanged; only show the syntax-highlighted preview. |

Implemented fallback flow for `:StrdlSnippets` when Telescope is unavailable:

```lua
-- Two-step vim.ui.select parity flow; no eval in any branch.
snippets.fallback_pick({ filter, bufnr, action })
```

The fallback first offers the canonical actions (`new_buffer`,
`insert_at_cursor`, `preview_only`) via `snippets.ACTIONS` and
`snippets.format_action`, then offers `snippets.available({ filter = filter })`
via `snippets.format_item`. An explicit `opts.action` skips the action prompt.
Exact key capture depends on the active `vim.ui.select` implementation; the Lua
action method is identical in both paths.

---

## 11. Session lifecycle, implemented workspace, and capture stubs

### 11.1 Session lifecycle

- The default session id is `default`; every API call and protocol request
  carries a `session`, defaulting to `default`.
- `start()` owns the Node helper and hidden Chromium and waits until `hello`
  succeeds and state is `ready`. It does not start audio and performs no
  gesture.
- `quit()` stops the scheduler, clears inline image placements, detaches the
  transport, and kills the helper plus Chromium.
- `connect()` attaches the transport to an existing session. If no helper
  process exists, the headless provider launches and owns one; it never performs
  a gesture.
- `disconnect()` detaches the transport but leaves the helper/Chromium alive;
  the helper reattaches its engine on the next `connect()`. A distinct
  unexpected helper exit is the only event that starts bounded internal
  reconnect/backoff, including a fresh handshake. Inline image cleanup runs on
  disconnect, as well as stop, quit, and `VimLeavePre`.
- There is **no hidden synced buffer**: Neovim buffers are the only source of
  code. `evaluate` receives explicit code plus `meta.bufnr`; no `get_code`
  /`set_code` mirroring exists.
- `VimLeavePre` reaps helper/Chromium, clears inline image placements, and drops
  consent state. Session persistence is never flushed automatically; it is
  written only by an explicit `strdl.session.save()` call.
- `sessions()` is experimental until P2; before then, use `status().session`.

```lua
-- Implemented state transitions:
-- 'absent' --start()--> 'starting' --hello + ready--> 'ready'
-- 'ready' --evaluate()--> 'evaluating' --result--> 'ready'
-- 'ready' --disconnect()--> 'disconnected' --connect()--> 'connecting' --> 'handshake' --> 'ready'
-- 'ready'|'evaluating'|'disconnected' --quit()--> 'absent'
-- errors transition to 'error'; VimLeavePre: any state -> 'absent'
-- (reap helper/Chromium, clear inline images, drop consent)
```

### 11.2 Workspace and project config

Precedence is **explicit `setup(opts)` > project `.strdl/config.json` >
defaults**. The project file named by `workspace.config_file` is data-only: no
callbacks, no code evaluation, no auto-eval. Only `config_version`,
`snippet_dirs`, `sample_root`, and numeric `audio.gain`
/`audio.output_latency_ms` are accepted; executable-style or unknown keys are
rejected with structured `StrdlLog` entries, and unsupported versions are
ignored non-fatally. Project-supplied roots do not grant trust implicitly: paths
outside explicit setup roots and the project root require
`workspace.accept_external(path)` (aliased as `workspace.trust(path)`) for the
current session under `snippets.trust_external = 'warn'|'allow'|'deny'`.
Accepting a directory also accepts files beneath it; symlinks resolve before
trust comparison. `deny` refuses new external paths and new acceptances; roots
accepted earlier in the session remain trusted until it ends.

```json
{
  "config_version": 1,
  "snippet_dirs": [".strdl/snippets"],
  "sample_root": "./samples",
  "audio": { "gain": 0.8, "output_latency_ms": 20 }
}
```

Snippet/pattern files may carry optional metadata comments:

```js
// @strdl title: BD groove
// @strdl tags: drums, house
// @strdl description: Four-on-the-floor kick sketch.
note("bd sd").slow(2)
```

`-- @strdl` is accepted as a compatibility alias. `title`, `tags`, and
`description` are metadata only and are never evaluated as pattern code. Snippet
entries use stable `snippet:<workspace-relative>` ids; sample entries use
`sample:<workspace-relative>` ids.

Insert and undo semantics:

- `new_buffer` opens the snippet in a new `strudel` buffer, leaving the caller
  untouched.
- `insert_at_cursor` inserts snippet lines into the calling buffer at the
  cursor, in a single undo block (contiguous inserts joined), preserving marks
  and not touching other buffers.
- `preview_only` changes no buffer.
- No action evaluates the snippet.

Recents (capped at 20) and favorites (capped at 100) are workspace-scoped,
versioned, and written under `stdpath('data')/strdl/workspace/`;
`workspace.store_state = false` disables storage. `workspace.sample_root`
(default `samples`) is a local sample directory resolved relative to the project
root. `:StrdlSamples [filter]`, `strdl.samples('local:', opts)`, and the `strdl`
Telescope `samples` export browse it recursively through the shared
picker/fallback. No remote sample fetch or auto-evaluation occurs.

### 11.3 Session persistence

`session.persist = false` by default. When enabled,
`strdl.session.save(name, state)` writes the supplied non-secret state under
`vim.fn.stdpath('data') .. '/strdl/sessions/<id>.json'`, and
`strdl.session.load(name)` reads it back. A name must be one safe filename
segment (`[%w_%-%.]+`, excluding `.` and `..`); `path`, `save`, `load` and
`delete` refuse traversal names rather than resolving outside the sessions
directory. Nothing is saved or restored automatically at startup or shutdown.
Autoplay consent is never persisted; any saved session still requires
`:StrdlEnableAudio` / `strdl.grant_autoplay()`.

### 11.4 Capture, OSC/MIDI, and audio knobs

`lua/strdl/export.lua` implements the `runtime.io.export`, `runtime.io.osc`, and
`runtime.io.midi` gates:

```lua
-- Explicit local exports; paths are resolved inside runtime.io.export.dir.
strdl.export.wav({ path?, session? }, callback)
strdl.export.png({ path?, source?, window? }, callback)
strdl.export.events({ path?, session? }, callback)

-- Local preview of an exported PNG (vim.ui.img) or WAV (consent-gated).
strdl.preview(path, callback)

-- Opt-in external configuration; both default to disabled.
strdl.export.configure_osc({ enable?, host?, port? }, callback)
strdl.export.configure_midi({ enable? }, callback)
```

The public facade exposes the same operations as `strdl.export_wav`,
`strdl.export_png`, `strdl.export_events`, `strdl.configure_osc`, and
`strdl.configure_midi`, and `strdl.preview`. The matching commands are
`:StrdlExportWav [path]`,
`:StrdlExportPng [path]`, `:StrdlExportEvents [path]`,
`:StrdlExportEvents [path]`, `:StrdlPreview [path]`,
`:StrdlConfigureOsc on|off [host] [port]`, and `:StrdlConfigureMidi on|off`.

- All export methods default to disabled (`runtime.io.export.wav/png/events =
  false`) and write only under `runtime.io.export.dir` (default
  `.strdl/export`). Client and helper both enforce the boundary.
- WAV export renders the active pattern with offline `renderPatternAudio()`,
  writes validated RIFF/WAVE bytes, and calls `initAudio()` afterward; the
  result reports `audio_reinitialized`. PNG export uses the helper's local PNG
  capture path and is unrelated to the retired visual snapshot command. Event
  export writes bounded JSONL containing only redacted structured fields.
- OSC defaults to `enable = false`, `host = '127.0.0.1'`, `port = 8080`; MIDI
  defaults to `enable = false`. No socket or MIDI access is requested unless
  explicitly enabled through `configure_osc` /`configure_midi`.
- `runtime.audio` defaults are `max_polyphony = 16`,
  `multi_channel_orbits = false`, `audio_device_name = false`, and
  `disable_worklets = false`. They are validated at setup, sent as
  `{ engine, io }` in `hello` /`connect`, and mapped to Strudel camelCase knobs
  by the helper. `max_polyphony`, `multi_channel_orbits` and `audio_device_name`
  are also session-only `config.set` paths used by the sidebar's web REPL Audio
  rows; a change reaches the engine on the next `hello` /`connect`, never an
  already connected session. `disable_worklets`, `gain`, `output_latency_ms` and
  web REPL editor/UI settings are not settable. Web REPL rows without a live
  target are labelled read-only in the sidebar and document the Neovim
  equivalent instead. The helper gates the four audio knobs on the
  handshake-reported `@strudel/web` version (minimum 1.3.0), reports
  `audio.applied` / `audio.ignored`, and leaves the engine config unchanged with
  an `audio_knobs_ignored` warning on an unresolvable or unsupported version.
  `custom` /`noop` providers ignore unsupported audio safely.
- No export or I/O action starts during evaluation. Audio still requires the
  existing per-session `:StrdlEnableAudio` grant before a pattern starts.

---

## 12. Planned initialization sequence

```text
plugin/strdl.lua
  └── require('strdl').setup(user_opts)
        ├── 1. Assert Neovim >= 0.11; validate config_version (default 1), migrate legacy keys,
        │      warn/drop unknown keys. No telemetry is emitted.
        ├── 2. Load project .strdl/config.json when trusted; apply precedence
        │      explicit setup > project config > defaults.
        ├── 3. Register filetype strudel via lua/strdl/filetype.lua + ftdetect/strudel.lua.
        ├── 4. Register ABI 15 parser pin 3.0.2, language strudel, scope source.strdl.
        ├── 5. Load queries/strudel/highlights.scm and locals.scm only.
        ├── 6. Register lsp/strudel_lsp.lua through vim.lsp.config(); enable on strudel buffers.
        │     └── Forward only the three allowed strudelLsp settings keys.
        ├── 7. Install ftplugin buffer options, keymaps (<leader>se; built-in grr, no bare gr),
        │      and Tree-sitter start hooks.
        ├── 8. Define commands/public API wrappers, including :StrdlEnableAudio, :StrdlPerf,
        │      :StrdlTutorial, bare :Strdl, :StrdlVisual on|off|toggle,
        │      retired :StrdlVisual* no-ops, and
        │      :StrdlHealth as an alias of :checkhealth strdl.
        ├── 9. Initialize logs, eval history (cap 200), status state, Strdl* autocommands, and
        │      VimLeavePre cleanup (reap helper/Chromium, clear inline images, drop consent).
        ├── 10. Prepare image-only inline visuals (vim.ui.img backend, widget rows);
        │       no windows, layouts, or text renderer are initialized.
        ├── 11. If Telescope is available, register the optional strdl.snippets extension;
        │       otherwise keep the parity vim.ui.select fallback ready. Never auto-eval.
        ├── 12. If session.persist = true, restore non-consent state from
        │       stdpath('data')/strdl/sessions/<id>.json; consent stays unset.
        └── 13. If runtime.enable and provider ~= 'noop':
              ├── select 'headless' as the default provider
              ├── keep 'custom'/'noop' available; browser-attach remains deferred/advanced
              ├── start() owns helper + hidden Chromium to ready, without audio
              ├── send hello; verify protocol_version = strdl/1; degrade without eval on mismatch
              ├── check consent state: false = no gesture, 'prompt' = ask only on explicit
              │   gesture and never auto-grant; consent is per session and not persisted
              ├── if auto_connect: connect() attaches transport without a gesture
              └── subscribe to status/log/error/visual_image and internal transport callbacks
```

Initialization must not start the Node helper when `runtime.enable = false` or
`provider = 'noop'`, must not open a visible browser window for the default
provider, and must not start audio, visuals, OSC, MIDI, or exports without the
explicit consent/config gates. All subsystems degrade independently: editing,
Tree-sitter, LSP, runtime evaluation, and visuals have separate failure
boundaries, so a failure in one does not disable the others.
