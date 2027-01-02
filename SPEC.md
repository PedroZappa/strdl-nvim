# strdl.nvim — Product and Technical Specification

**Status:** All work packages WP0–WP13 are implemented and recorded in
[`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md). `v0.1.0` is tagged
and published; `v1.0.0` release-readiness work is tracked in
[`CHANGELOG.md`](CHANGELOG.md) and [`docs/RELEASE.md`](docs/RELEASE.md). WP10 is
implemented: data-only project config, deterministic snippet trust/state, and
local sample browsing. Visuals are now image-only inline through `vim.ui.img`
per [ADR-0044](docs/adr/0044-native-image-backend.md), which supersedes the
renderer choice in [ADR-0041](docs/adr/0041-image-only-inline-visuals.md); older
native/window/fallback decisions remain in historical records but are
superseded. Future improvements and deferred items live in
[`docs/ROADMAP.md`](docs/ROADMAP.md). This specification describes the
implemented contract; where a detail is still aspirational it is marked as such.

**Name:** `strdl.nvim` — chosen to avoid the existing `gruvw/strudel.nvim` and
Strudel's unofficial-name guidance. See
[section 14](#14-risks-open-questions-and-decisions).

This specification defines a Neovim plugin for Strudel live coding. It is
grounded in the published research in
[`strudel-lsp-server`](https://github.com/PedroZappa/strudel-lsp-server),
[`tree-sitter-strdl`](https://github.com/PedroZappa/tree-sitter-strdl), and
[Strudel](https://codeberg.org/uzu/strudel), plus Neovim's built-in LSP and
Tree-sitter APIs.

### Related documents

- [README](README.md)
- [Vim help reference](doc/strdl.txt)
- [Architecture decision records](docs/adr/)
- [Implementation plan](docs/IMPLEMENTATION_PLAN.md)
- [Test and CI plan](docs/TEST_PLAN.md)
- [Plugin skeleton and interfaces](docs/PLUGIN_SKELETON.md)
- [ADR index](docs/adr/README.md): decisions 0001–0041, including
  [0012](docs/adr/0012-explicit-autoplay-consent.md) (audio consent),
  [0013](docs/adr/0013-versioned-helper-protocol.md) (protocol/stability),
  [0014](docs/adr/0014-session-lifecycle-and-cleanup.md) (sessions),
  [0015](docs/adr/0015-evaluation-policy-and-api-parity.md) (eval/API),
  [0016](docs/adr/0016-visual-source-window-and-accessibility-contract.md)
  (visuals), [0017](docs/adr/0017-linux-macos-first-release-platforms.md)
  (platforms), [0018](docs/adr/0018-project-config-and-snippet-trust.md)
  (workspace trust), [0019](docs/adr/0019-capture-export-and-external-io.md)
  (I/O), [0020](docs/adr/0020-local-strudel-assets.md) and
  [0021](docs/adr/0021-hydra-local-assets.md) (local assets),
  [0022](docs/adr/0022-upgrade-package-pins.md) (pins),
  [0023](docs/adr/0023-opt-in-tooling-bootstrap.md) (bootstrap),
  [0024](docs/adr/0024-v1-api-stability.md) (API tiers),
  [0025](docs/adr/0025-license-and-provenance-audit.md) (licensing),
  [0026](docs/adr/0026-privacy-and-security-boundaries.md) (privacy),
  [0027](docs/adr/0027-language-tooling-evolution-decisions.md) (language
  tooling), and [0028](docs/adr/0028-visual-performance-and-export-decisions.md)
  (visual/export performance), and
  [0041](docs/adr/0041-image-only-inline-visuals.md) (image-only inline visuals,
  superseding earlier visual decisions), and
  [0044](docs/adr/0044-native-image-backend.md) (`vim.ui.img` backend,
  supersedes the renderer choice in 0041).

Locked decisions: `strdl.nvim`; Lua module `strdl`; commands `:Strdl*` with
health at `:checkhealth strdl` (`:StrdlHealth` is an alias); filetype `strudel`
for `.strudel` /`.strdl`; Neovim 0.11+ built-in `vim.lsp` with no mandatory
`nvim-lspconfig`; published `strudel-lsp-server@1.9.4` over stdio with only
`strudelLsp.diagnostics.enabled`, `strudelLsp.diagnostics.severity`, and
`strudelLsp.inlayHints.enabled`; Tree-sitter ABI 15 with parser pin
`tree-sitter-strudel@3.0.2`, language `strudel`, scope `source.strdl`, and only
`highlights.scm` + `locals.scm`; a **hidden headless Strudel engine with no
visible browser window** owned by a local Node helper; **image-only inline
visuals** (real `@strudel/draw` canvas PNG frames rendered by `vim.ui.img`),
with no text/ASCII rendering, no managed visual windows or layouts, and no
backend fallback ([ADR-0044](docs/adr/0044-native-image-backend.md), superseding
the renderer choice in [ADR-0041](docs/adr/0041-image-only-inline-visuals.md));
an **optional Telescope snippets extension** with `vim.ui.select` fallback; no
auto-eval-on-pick; whole-buffer eval as the canonical default with explicit
fragments; no telemetry; Linux/macOS as first-release supported platforms, with
Windows later/best-effort.

## 1. Purpose

`strdl.nvim` makes Neovim a first-class Strudel environment by combining:

1. **Tree-sitter** for immediate syntax highlighting, structure-aware selection,
   folding, and eval-range discovery.
2. **The Strudel language server** for completion, hover, signature help,
   conservative diagnostics, navigation, refactors, semantic tokens, and
   mini-notation assistance.
3. **A hidden runtime engine** that runs Strudel with Web Audio, Hydra, and
   `@strudel/draw` in a headless browser process controlled by a local Node
   helper. No browser window needs to be opened or managed by the performer.
4. **An inline image visual pipeline** that renders real `@strudel/draw` canvas
   PNG frames under the evaluated code line through `vim.ui.img`, with no text
   renderer or managed window.
5. **A snippet browser** built around an optional Telescope extension for
   quickly finding, previewing, loading, or inserting saved Strudel snippets.

The plugin must optimize for a performer: fast, quiet, predictable, and
recoverable. Editor work must never block typing or introduce surprising modal
prompts during a set.

## 2. Goals and non-goals

### Goals

- Neovim 0.11+ support with no mandatory Neovim plugin dependency. Telescope is
  optional; `vim.ui.img` (Neovim 0.13+) is required only for visuals and is
  never installed by the plugin.
- Canonical filetype `strudel` for `.strudel`, with `.strdl` accepted as an
  alias.
- LSP integration through built-in `vim.lsp`; no `nvim-lspconfig` requirement.
- Tree-sitter integration through the `tree-sitter-strdl` grammar.
- Whole-buffer evaluation as the safe default, plus explicit node, line, and
  selection evaluation implemented by the plugin.
- A headless engine that provides Web Audio, `@strudel/draw`, and Hydra without
  a visible browser window.
- Visual output inside Neovim: inline PNG frames from the real `@strudel/draw`
  canvas, rendered only by `vim.ui.img`.
- An optional `:Telescope strdl snippets` picker with a builtin fallback.
- Session controls: start/quit engine, connect/disconnect transport, stop, hush,
  panic, tempo, mute, bounded eval history, and structured logs.
- Explicit, per-session audio consent; no simulated browser gesture without it.
- Diagnostics and UI that respect incomplete live-coding input.
- Actionable health checks, exportable health reports, and documentation.

### Non-goals

- Reimplementing `strudel-lsp-server`, the grammar, or the Strudel
  compiler/scheduler.
- Requiring the performer to open, focus, or manually attach to a browser
  window.
- Guaranteeing any visual output on a terminal where `vim.ui.img` cannot render;
  in that case one non-modal notice is shown and no visual is rendered. Audio is
  unaffected. **Operator-confirmed permanent non-goal (2026-12-22, R-119):**
  `vim.ui.img` (Neovim 0.13+, Kitty protocol) remains the only visual backend;
  no ASCII/text fallback or alternate graphics protocol will be added.
- Becoming a complete ECMAScript/TypeScript language server.
- Aggressive auto-formatting on save or eval.
- Auto-evaluating a picked snippet on open.
- Persistent audio grants or browser-profile persistence by default; consent is
  per session.
- A hidden synced composition buffer; eval carries an explicit `bufnr` instead.
- Telemetry. All timing, diagnostics, frames, and composition text stay local.
- Audio, MIDI and OSC input in the hidden runtime at the pinned Strudel 1.4.0
  packages (R-121 confirmed 2026-12-22). Output gates are opt-in; adding input
  requires an explicit ADR, per-session capture consent, device/sysex choice,
  gating in the evaluation path, cleanup and deterministic fakes.
- Shared-clock / phase-locked multi-session playback (R-122 confirmed
  2026-12-22, superseding ADR-0037 as a design record). Each named session
  owns an isolated hidden Chromium and AudioContext; `session.persist` provides
  opt-in data-only state, never browser-profile state.
- Claiming the official "strudel" project name without checking upstream naming
  policy.

## 3. Experience principles

1. **Never block the performer.** All LSP, runtime, capture, and image work is
   asynchronous.
2. **Quiet by default.** Diagnostics do not flash on every keystroke; inlay
   hints are opt-in.
3. **Whole-buffer is canonical; fragments are explicit.** Strudel's own editor
   evaluates the whole document. Partial evaluation is a plugin feature with
   clear semantics.
4. **No visible browser required.** The engine runs hidden; the performer stays
   in Neovim.
5. **Visuals are image-only and fail quietly.** Render real canvas frames inline
   when `vim.ui.img` works; otherwise show one notice and no visual. Never
   substitute text or open a window.
6. **Always recoverable.** Every eval is recorded; stop/hush/panic is one
   keystroke away; runtime errors are non-modal.
7. **Independent layers.** Editing, Tree-sitter, LSP, runtime, visuals, and
   Telescope each work or fail independently.
8. **No surprise rewrites.** No buffer mutation or implicit reformatting on eval
   or snippet insertion beyond the explicit insert action.
9. **Local-first and private.** Code, frames, and events are never sent to an
   external service. Only the explicitly configured local engine receives code.
10. **Consent before audio.** No autoplay gesture is simulated unless the
    performer granted it for this session.
11. **Ownership is explicit.** The plugin kills only processes it started;
    disconnect never kills an external helper.

## 4. Feature inventory

Priority: **P0** = first release, **P1** = important follow-up, **P2** =
later/optional.

| ID | Feature | Priority | Summary |
| --- | --- | --- | --- |
| F-01 | Filetype and buffer setup | P0 | Detect `.strudel` / `.strdl`, set options, start Tree-sitter and LSP. |
| F-02 | Tree-sitter highlighting and structure | P0 | Register the ABI 15 parser, load official queries, folds, incremental selection. |
| F-03 | LSP lifecycle | P0 | Launch `strudel-lsp-server@1.9.4` over stdio, attach per root, sync settings. |
| F-04 | Completion, hover, signature help | P0 | Surface LSP features with live-coding-friendly mappings. |
| F-05 | Diagnostics UX | P0 | Conservative, non-blocking diagnostics with mute/toggle controls. |
| F-06 | Headless runtime engine | P0 | Start a hidden Chromium-backed Strudel engine through a local Node helper. |
| F-07 | Structure-aware evaluation | P0 | Evaluate buffer (no-argument default), node, line, or selection with explicit `bufnr`. |
| F-08 | Stop, hush, panic, tempo, status | P0 | Distinguish stop from hush; hardened panic also cancels queued/auto eval. |
| F-09 | Inline and full-window draw-canvas images | P0 | Render real `@strudel/draw` canvas PNG frames inline for underscore graphics calls (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, `_animate`), and as full-window `vim.ui.img` backgrounds for the ten underscoreless REPL methods (`pianoroll`, `punchcard`, `wordfall`, `spiral`, `pitchwheel`, `scope`, `tscope`, `fscope`, `spectrum`, `animate`) plus Hydra (ADR-0068). |
| F-10 | Hydra runtime support | P0 | Hydra/WebGL runs in the hidden engine with opt-in inline or whole-window `vim.ui.img` background presentation (`:StrdlVisual hydra`, `:StrdlVisual hydra background`); `feedStrudel` parity remains open (R-130, ADR-0057/0060). |
| F-11 | Native pattern renderer | Removed (ADR-0041) | No `steps` view, extmark grid, or text renderer; the helper's `native` stream is a transport-only event pump. |
| F-12 | Image backend | P0 | `vim.ui.img` only on Neovim 0.13+; no `image.nvim`/ueberzugpp/ANSI/ASCII detection or fallback. |
| F-13 | Telescope snippets extension | P0 | Optional `:Telescope strdl snippets`; `vim.ui.select` fallback has identical actions. |
| F-14 | Mini-notation assistance | P1 | Step/operator completion and hover inside mini strings via LSP. |
| F-15 | Navigation and refactors | P1 | Definition via `grr`, references, symbols, rename, code actions, document highlights. |
| F-16 | Eval history and replay | P1 | Inspect a bounded (200-entry) history, re-send, undo via stop/replay. |
| F-17 | Auto-eval mode | P1 | Opt-in debounced eval with `refresh_only` default and cancellation guards. |
| F-18 | Import-aware workspace UX | P1 | Import path completion and bounded cross-file navigation. |
| F-19 | Runtime log/error bridge | P0 for eval milestone | Surface `strudel.log` events and promote `state.evalError` to the first eval milestone. |
| F-20 | Multi-session management | P2 | Named engine sessions bound to sets of buffers; `strdl.sessions()` stays experimental. |
| F-21 | Sample and effect browser | P2 | Browse library functions/samples and insert them. |
| F-22 | Audio consent / autoplay control | P0 | `autoplay_gesture = false` default, `:StrdlEnableAudio` and `strdl.grant_autoplay()` per session. |
| F-23 | Helper and protocol versioning | P0 | `config_version = 1`, protocol `strdl/1`, handshake with helper/package/Chromium versions and capabilities. |
| F-24 | Session lifecycle and cleanup | P0 | Default session `default`, owned start/quit, external connect/disconnect, `VimLeavePre` cleanup. |
| F-25 | Eval policy and live-safety | P0/P1 | Latest-only in-flight policy, non-modal refresh-only auto-eval, strict ordering, cancellation. |
| F-26 | Performance budgets and metrics | P1 | `eval_budget_ms = 16`, `frame_budget_ms = 4`, metrics, `strdl.perf()` / `:StrdlPerf`. |
| F-27 | Observability and errors | P1 | Structured logs with levels/source/time/redaction, stable event/status schemas, `health_report()`. |
| F-28 | Visual configuration | Reduced (ADR-0041) | `visual.enable`, `visual.slider.enable`, `visual.inline.image_backend`, `visual.image.fps`, `visual.image.max_frame_bytes`, and `visual.source_highlight.*`; no layouts, snapshots, summaries, or glyph/palette options. |
| F-29 | Workspace config and snippet trust | P1 | `.strdl/config.json` data-only precedence, `@strdl` metadata, recents/favorites, external-dir warning. |
| F-30 | Local samples and browsing | P2 | `samples('local:')` root and sample browser. |
| F-31 | Capture and export | P2 | WAV via `renderPatternAudio()` with audio reinit, event-log JSON; PNG now, GIF later. |
| F-32 | Optional OSC / WebMIDI | P2 opt-in | Helper WebSocket OSC with host/port; WebMIDI output; both off by default. |
| F-33 | Distribution and stability | P1 | Semver/API tiers, migration policy, lazy.nvim/packer recipes, on-demand generated `doc/tags`, Node 24 CI, AGPL check. |
| F-34 | Onboarding and UX | P1 | `:StrdlTutorial`, bare `:Strdl` dashboard, optional `ic`/`ac` text objects, glossary, troubleshooting. |
| F-35 | Session persistence | P2 | Named sessions and explicit `strdl.session.save()` state under `stdpath('data')`, gated by opt-in `session.persist = true`; no browser-profile state. |
| F-36 | Shared-clock / multi-instance sync | P2 deferred | Explore `sync`/`NeoCyclist` only after multi-session proves useful. |

## 5. Architecture

```text
Neovim buffer (filetype=strudel)
  ├── ftplugin / autocmds ───── buffer options, keymaps, statusline
  ├── Tree-sitter ───────────── highlighting, folds, eval node range
  ├── vim.lsp ───────────────── strudel-lsp-server@1.9.4 over stdio
  │     └── completion, hover, diagnostics, symbols, semantic tokens, mini notation
  ├── snippets ──────────────── Telescope extension (optional)
  │     └── vim.ui.select fallback
  └── runtime bridge ────────── provider abstraction
        ├── headless provider ─ Node helper ─ hidden Chromium
        │                                      ├── @strudel/web + superdough (Web Audio)
        │                                      ├── @strudel/draw canvas (pianoroll/spiral/scope)
        │                                      ├── @strudel/hydra (WebGL)
        │                                      └── window.strudelMirror / .repl
        ├── custom provider
        └── noop provider (editing only)

Hidden engine ── JSON-lines ──> Neovim
  └── visual_image (local PNG path) ──> vim.ui.img inline placement
      (the helper's native event pump drives emission; it renders no text)
```

### Module layout

```text
lua/strdl/
  init.lua                 setup() and public API
  config.lua               defaults, validation, migration
  health.lua               :checkhealth strdl
  filetype.lua             filetype detection and buffer setup
  ts.lua                   parser/query registration and node helpers
  lsp.lua                  LSP config, attach hooks, settings sync
  keymaps.lua              default and user mappings
  commands.lua             :Strdl* commands
  eval.lua                 eval scope resolution, composition, bounded history, cancellation
  logs.lua                 structured log/error bridge and redaction
  perf.lua                 eval/frame budget metrics for strdl.perf()
  sessions.lua             default session lifecycle and ownership (experimental API)
  capture.lua              WAV/PNG/event-log export and optional OSC/MIDI
  onboarding.lua           tutorial buffer and dashboard
  ui.lua                   statusline, eval marks, floating previews
  api.lua                  stable programmatic API
  workspace.lua            data-only project config, external trust, and versioned state
  snippets.lua             snippet discovery, metadata, and fallback picker
  samples.lua              local sample discovery and shared picker source
  telescope.lua            shared Telescope picker implementation
  visual.lua               image-only inline visual setup and retired command no-ops
telescope/_extensions/
  strdl.lua                thin Telescope entrypoint for snippets and samples
  runtime/
    init.lua               provider interface and session state machine
    protocol.lua           JSON-lines framing and correlation
    headless.lua           client for the Node helper
    custom.lua             user-supplied provider adapter
    noop.lua               editing-only provider
  visual/
    runtime.lua            visual_image subscription and inline image lifecycle
    widgets.lua            detection of graphics calls for source rows
    native_img.lua         vim.ui.img inline PNG placement and per-widget cleanup
runtime-helper/            small Node bridge + bundled local engine page
  package.json
  package-lock.json        authoritative helper/@strudel version pins for releases
  protocol.mjs             shared JSON-lines envelope helpers
  index.mjs                helper entry point
  browser.mjs              hidden Chromium lifecycle
  engine.mjs               @strudel/web bootstrap
  visuals.mjs              canvas capture and event normalization
  events.mjs               page to JSON-lines bridge
  public/index.html        bundled @strudel/web host page
ftdetect/strudel.lua
ftplugin/strudel.lua
lsp/strudel_lsp.lua
queries/strudel/{highlights,locals}.scm
plugin/strdl.lua
doc/strdl.txt
tests/
```

### Key design decisions

- Target Neovim 0.11+ and use `vim.lsp.config()` / `vim.lsp.enable()`; retain a
  `vim.lsp.start()` fallback only if 0.10 support is added later.
- Require a Tree-sitter runtime supporting **ABI 15**. The grammar declares
  `LANGUAGE_VERSION 15`; older runtimes cannot load it.
- Use `strudel` as both the canonical Neovim filetype and Tree-sitter language
  name. The grammar scope is `source.strdl` and injection regex is `^strudel$`;
  `.strdl` maps to the `strudel` filetype.
- Do not require `nvim-lspconfig`. Ship an `lsp/strudel_lsp.lua` config in
  `runtimepath`.
- Keep Tree-sitter syntax-only. All semantic knowledge comes from the LSP.
- Ship official `highlights.scm` and `locals.scm` under `queries/strudel/`. Do
  not invent upstream queries that do not exist (`injections.scm`, `tags.scm`,
  `folds.scm`, `indents.scm`).
- Detect an existing ABI 15 `strudel` parser automatically. Building the pinned
  `tree-sitter-strudel@3.0.2` parser requires `npm`, `tar`, and `tree-sitter`
  CLI >= 0.25 and is opt-in via `parser.auto_install = true` or
  `require('strdl.ts').install()`; no network or compiler side effect occurs by
  default.
- The LSP contract targets the **published `1.9.4` ** server. Server `1.1.0`
  published pull diagnostics, semantic-token range/delta and signature-help
  range additively (server ADR-138), negotiated only when the client requests
  them (server ADR-198); this plugin deliberately does not depend on those
  additions and keeps capability gating conservative. Formatter-backed
  formatting is used only through capability-gated standard LSP formatting
  methods.
- The Node helper is optional: Tree-sitter and LSP work without it, and
  `provider = 'noop'` / `runtime.enable = false` are first-class modes.
- Strudel has **no documented HTTP/WebSocket remote-evaluation endpoint**. The
  headless provider therefore runs the engine itself and controls it through the
  local Node helper, rather than requiring a visible page.
- The engine is hidden by default. A visible debug mode may be added for
  troubleshooting, but it is not the normal workflow.
- Browser audio requires a user gesture. The provider must obtain explicit
  consent before sending any gesture/autoplay workaround, even in hidden mode.
- The internal Strdl Editor Engine (ADR-0032) is opt-in via
  `editor.enable = false`. It supplies namespace-owned extmarks and provider
  registration with native Neovim APIs; it does not replace LSP, Tree-sitter, or
  the visual subsystem. Its interaction layer aggregates provider context with
  the published `textDocument/hover` result in one managed float. Its editing
  layer adds opt-in mini-notation spans/step navigation and structural selection
  that reuse `eval.node_range`; it adds no default mappings and never mutates
  the buffer for selection. Built-in LSP, Tree-sitter, Inspector, Formatter, and
  opt-in Reference providers are independently enableable adapters; the
  formatter provider only calls capability-gated `vim.lsp.buf.format`, and the
  Reference provider appends bounded, offline function context from the vendored
  `@strudel/reference` dataset without replacing LSP hover (ADR-0039).
  `editor.runtime_visual` is the image-only inline visual switch: it renders
  inline images only under the latest `StrdlEvalPre` source anchor through the
  shared `source_map`, and renders nothing where no anchor exists. Opt-in
  `editor.navigation`, `editor.documentation`, `editor.semantic_highlights`, and
  `editor.panels` add fast live-set navigation, shortcut documentation, advisory
  highlight layers, and a managed live-set panel; all remain inside ADR-0032
  boundaries. ADR-0040 adds an independent, opt-in
native right-hand sidebar `strdl://sidebar` (`:StrdlReference [word]`) with
Current, Reference, Resources, and Live set sections; it reads the offline
reference data directly, does not require the editor engine, and never
auto-evaluates copied examples. The Current section shows the word under the
code cursor on a short debounce: `reference.sidebar.follow_cursor` defaults to
`true` and can be set to `false` to pin only through `strdl.sidebar.pin()`.
The sidebar window shows relative line numbers by default:
`reference.sidebar.relative_numbers = true` sets `relativenumber` without
absolute numbering; `n`, the Settings row and
`strdl.sidebar.toggle_relative_numbers()`
toggle it session-only and write no config file.
- The opt-in MCP client (`editor.mcp`, ADR-0064) is a read-only editor
  integration, not a language server. `setup()` only records its settings; the
  first request lazily starts a locally configured `strudel-mcp` stdio binary,
  performs a JSON-RPC `initialize` handshake and exposes `strudel_lookup` and
  `strudel_inspect` through `strdl.mcp.lookup/inspect` and thin
  `:StrdlMcpLookup` / `:StrdlMcpInspect` commands. It never evaluates code,
  writes a buffer, installs or downloads anything, or changes a version pin.
  The offline reference (ADR-0039) remains the deterministic default.
- Visual output is image-only: real `@strudel/draw` canvas PNG frames emitted
  as `visual_image` events and placed inline by `vim.ui.img` under the line that
  evaluated the graphics call, plus opt-in window-sized negative-z backgrounds
  for underscoreless draw methods and Hydra (ADR-0060/0068). There is no text
  renderer or managed visual window. See
  [ADR-0041](docs/adr/0041-image-only-inline-visuals.md) for the image-only
  boundary and [ADR-0044](docs/adr/0044-native-image-backend.md) for the
  backend.
- `vim.ui.img` is the only visual backend. On Neovim 0.11/0.12 it is
  unavailable; one non-modal notice is shown, no visual is rendered, and audio
  evaluation continues. A failed render behaves the same way.
- Telescope is optional. The plugin registers an extension only when Telescope
  is available and otherwise provides `:StrdlSnippets` backed by
  `vim.ui.select`; both pickers expose the same default/insert/preview actions.
- All helper messages use envelope version `strdl/1`; the handshake carries
  helper, protocol, bundled `@strudel` package, Chromium, and capability
  information. Exact helper/package versions come from the helper lockfile and
  are recorded in release docs, never guessed here.
- Audio consent is per session: `runtime.engine.autoplay_gesture = false` means
  never simulate a gesture, while `'prompt'` asks on first audio start. The
  helper enforces consent independently of the Lua side.
- There is exactly one default session, `default`. `:StrdlStart` owns helper and
  Chromium processes; `:StrdlConnect` attaches to an external helper;
  `:StrdlDisconnect` never kills it. `VimLeavePre` cleans up anything the plugin
  owns.
- Evaluation carries an explicit `bufnr` and no hidden synced buffer.
  `:StrdlEval` / `strdl.eval()` with no arguments mean `buffer`; `<leader>se`
  remains `auto`.
- Auto-eval defaults to `refresh_only`: it may refresh a running set but must
  not start one. A skipped not-started eval is a non-modal notice. At most one
  eval is in flight, with latest-only coalescing.
- Evaluation detects graphics calls in the source (`_pianoroll`, `_punchcard`,
  `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, and plugin-specific
  `_animate`) and registers the source row. The hidden page calls the pinned
  painters on real offscreen `@strudel/draw` canvases and emits `visual_image`
  events carrying a local PNG path plus optional `seq`, `width`, `height`, and
  `source = 'canvas'`. `vim.ui.img` places those frames inline below the source
  row. No pixel bytes enter `strdl/1`, no visible window is created, and the
  source buffer is never mutated. All earlier window names, layouts, frames,
  geometry feeds, text summaries, and fallbacks are removed by
  [ADR-0041](docs/adr/0041-image-only-inline-visuals.md).
- The helper keeps its `native` source and visual control methods as a
  transport-only event pump that drives `visual_image` emission; its advertised
  capabilities are retained for protocol compatibility but do not describe a
  renderer. No pattern text is rendered in Neovim.
- If `vim.ui.img` is unavailable (including Neovim 0.11/0.12), disabled, or a
  render fails, the plugin emits one non-modal notice per session and renders
  nothing. No ASCII/text or window fallback exists; audio evaluation is
  unaffected.
- Linux and macOS are the first-release targets; Windows is later/best-effort.
  Kitty graphics are the best path for `vim.ui.img` (the renderer handles tmux
  DCS passthrough), with WezTerm/iTerm2/tmux passthrough best-effort. There is
  no text fallback.

## 6. Configuration

Default config schema for `config_version = 1` (implementation status is tracked
in [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md)):

```lua
require('strdl').setup({
  config_version = 1, -- root schema version; 1 is the initial proposed schema
  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    language = 'strudel',
    scope = 'source.strdl',
    -- Editor parser pin; ADR-0084 records the 3.0.2 CST and query contract.
    -- The published LSP 1.9.4 server bundles the same 3.0.2 grammar.
    pin = '3.0.2',
    -- Existing parsers are detected automatically. Building the pinned parser
    -- through npm/tree-sitter is opt-in; no download happens by default.
    auto_install = false,
  },

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.9.4',
    -- Plugin convention only; the server does not define root markers.
    root_markers = { 'package.json', '.git' },
    settings = {
      strudelLsp = {
        diagnostics = {
          enabled = true,
          severity = {}, -- exact codes only; see 9.3
        },
        inlayHints = { enabled = false },
      },
    },
    completion = {
      autotrigger = true,
      identifier_trigger = true, -- built-in omnifunc on identifier prefixes
      widget_options = true, -- option-key completion inside widget { ... }
    },
    semantic_tokens = true,
    folding = 'treesitter',
  },

  debug = {
    enable = false,
    level = 'info', -- 'debug' | 'info' | 'warn' | 'error'
    include_code = false, -- never log full compositions or base64 frames by default
  },

  runtime = {
    enable = true,
    provider = 'headless', -- 'headless' | 'custom' | 'noop'
    default_session = 'default',
    protocol = 'strdl/1', -- JSON-lines envelope version; helper must agree
    helper = false, -- false | { path = string }; no version fields are config keys
    engine = {
      mode = 'hidden', -- hidden is the only supported mode
      url = false, -- false = bundled local engine page
      chromium = false, -- false = discover a system browser; string = explicit path
      launch_args = {},
      cdp_port = 0, -- inert; no CDP TCP port is opened (ADR-0008, ADR-0071)
      feed_strudel = false, -- opt-in Hydra feedStrudel parity (R-130)
      soundfonts = { enable = false, dir = false }, -- user-supplied loopback SF2 JS
      -- false = never simulate a gesture; 'prompt' = ask on first audio start.
      autoplay_gesture = false,
      headless_browser = true,
    },
    -- Canonical audio schema: these Lua snake_case names mirror the Strudel
    -- knobs maxPolyphony, multiChannelOrbits, audioDeviceName, and
    -- disableWorklets. The older runtime.engine.audio and capture.* planning
    -- names were never accepted by config_version = 1 and are not migrated.
    audio = {
      gain = 1.0,
      output_latency_ms = 20,
      max_polyphony = 16,
      multi_channel_orbits = false,
      audio_device_name = false, -- false = configured system output
      disable_worklets = false,
    },
    io = {
      osc = { enable = false, host = '127.0.0.1', port = 8080 },
      midi = { enable = false },
      export = { dir = '.strdl/export', wav = false, png = false, events = false },
    },
    adapter = false, -- false | user-supplied provider table
    auto_connect = true, -- attach to the owned helper; :StrdlConnect targets an external one
    reconnect = true, -- bounded internal retry on unexpected helper exit; no extra keys
    timeout_ms = 10000,
    auto_eval = false,
    eval = {
      -- Fragment scopes must include buffer declarations so identifiers resolve.
      fragment_context = 'definitions', -- 'none' | 'definitions' | 'full'
      autostart = true,
      should_hush = { buffer = true, fragment = false },
      auto_eval_mode = 'refresh_only', -- 'refresh_only' | 'autostart'
      on_save = true,
      in_flight = 'latest', -- latest manual eval supersedes queued work; never concurrent
      debounce_ms = 250,
    },
    network = { sample_maps = true, websocket = false }, -- opt-in ws/wss signal
    history = { max_entries = 200 },
    performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true },
    safety = {
      require_parse_ok = true,
      max_code_bytes = 65536,
    },
  },

  visual = {
    enable = false, -- :StrdlVisual on enables inline frames; eval is audio-only while off
    slider = { enable = true, mouse = false }, -- live extmarks; opt-in mouse drag
    -- Readability aids for opt-in full-window background visuals (ADR-0080).
    background = { scrim = true, high_contrast = true },
    inline = { image_backend = 'vim.ui.img' },
    image = { fps = 12, max_frame_bytes = 1048576 },
    -- Editor decoration for the currently sounding mini-notation token.
    source_highlight = {
      enable = true,
      highlight = 'StrdlVisualSource',
      max_entries = 256,
      fps = 30,
    },
  },

  workspace = {
    config_file = '.strdl/config.json', -- data only; no Lua execution
    sample_root = 'samples', -- local browsing root, relative to the project root
    store_state = true, -- false disables recents/favorites storage
    -- false = STRUDEL_VAULT_PATH, then ~/C0D3/STRUDEL/strudel.vault
    vault_dir = false,
  },

  session = { persist = false }, -- opt-in local session state

  reference = {
    sidebar = {
      enable = true, auto_open = true, width = 54, follow_cursor = true,
      default_section = 'reference', icons = true, relative_numbers = true,
    },
  },

  editor = {
    enable = false, -- opt-in internal editor engine (ADR-0032)
    providers = {
      lsp = true, treesitter = true, inspector = false, formatter = false,
      reference = false,
    },
    runtime_visual = true,
    navigation = false,
    documentation = false,
    semantic_highlights = false,
    panels = false,
    mcp = { enable = false, command = false, timeout_ms = 5000 }, -- opt-in, read-only
  },

  snippets = {
    dirs = {}, -- discovery roots; add trusted directories explicitly
    builtin = true, -- shipped official-docs snippets; false hides them
    trust_external = 'warn', -- 'warn' | 'deny' | 'allow'; enforced by WP10
    -- Stable snippet:<workspace-relative> ids, optional @strdl metadata,
    -- bounded recents/favorites, and explicit external-path acceptance.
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
})
```

`visual_image` is the visual event contract; it carries a local PNG path and
bounds metadata, not pixel bytes. The helper's `native` stream and its
advertised sources/capabilities remain transport-only internals. Legacy visual
keys (`sources`, `default_source`, `layout`, `eval_inline`, `visual.native.*`,
`visual.accessible.*`, `visual.image.backend`, `visual.inline.max_lines`,
`show_header`) are ignored with warnings and are not migrated into removed keys.
See [section 9.8](#98-visual-output) and
[`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md).

Only these LSP settings keys are valid: `strudelLsp.diagnostics.enabled`,
`strudelLsp.diagnostics.severity`, and `strudelLsp.inlayHints.enabled`. Unknown
keys are ignored by the server and must not be invented by the plugin.

Configuration precedence is built-in defaults < data-only project config
(`.strdl/config.json`) < explicit `setup()` options; it is behavior implemented
by `lua/strdl/workspace.lua`, not a config key. Unknown user keys are warned
about and dropped before any subsystem starts.

**Versioning and migration policy:** `config_version` identifies the root config
schema; version 1 is the current schema. `setup()` validates the version, warns
non-modally about unknown keys, and refuses to silently coerce incompatible
shapes. Deprecated keys are accepted with a one-release warning and removed in
the next major version; migration notes belong in release docs. Persisted data
(snippet recents/favorites, saved session state) carries its own version and can
be disabled. API stability tiers are implemented as stable (`config_version`,
canonical commands/API, `strdl/1` envelope), opt-in-stable (perf metrics,
capture exports), and experimental (`strdl.sessions()`, multi-session,
OSC/MIDI); see [ADR-0024](docs/adr/0024-v1-api-stability.md). Breaking changes
require a version bump and release-note migration steps. See
[ADR 0013](docs/adr/0013-versioned-helper-protocol.md) (protocol/stability).

## 7. Commands and public API

This is the canonical command/API table; the same table appears in the
[README](README.md) so help, docs, and user-facing summary cannot drift.

| Command | Lua API | Purpose |
| --- | --- | --- |
| `:Strdl` | `strdl.overview()` / `strdl.dashboard()` | Dashboard: session, runtime, LSP, and visual state with common actions. |
| `:StrdlEval [scope] [bufnr]` | `strdl.eval({ scope = 'buffer', bufnr = nil })` | Evaluate `auto`, `node`, `line`, `selection`, or `buffer`; no arguments mean `buffer` in the current buffer. |
| `:StrdlStop` | `strdl.stop()` | Stop the scheduler via `repl.stop()`. |
| `:StrdlPause` | `strdl.pause()` | Pause while preserving phase where the runtime supports it. |
| `:StrdlHush` | `strdl.hush()` | Global hush: clear named patterns and transforms. |
| `:StrdlPanic` | `strdl.panic()` | Harden stop: cancel queued/auto eval, then mute, stop, and hush. |
| `:StrdlTempo {bpm}` | `strdl.tempo(bpm)` | Set tempo; the mapping prefills the command line, with no modal prompt. |
| `:StrdlMute` | `strdl.mute()` | Toggle mute on the active runtime. |
| `:StrdlStart` | `strdl.start()` | Create/own the helper and hidden Chromium; reach `ready` without audio. |
| `:StrdlQuit` | `strdl.quit()` | Stop scheduler, clear inline image placements, and kill owned processes. |
| `:StrdlConnect` | `strdl.connect()` | Attach the Lua transport to an already-running helper/custom provider. |
| `:StrdlDisconnect` | `strdl.disconnect()` | Detach the transport without killing the process. |
| `:StrdlEnableAudio` | `strdl.grant_autoplay()` | Grant audio-gesture consent for this session only. |
| `:StrdlGo` | `strdl.go()` | Enable inline visuals, start the runtime, grant audio, then evaluate the whole buffer; stages are chained and a failure stops the chain. |
| `:StrdlVisual [on\|off\|toggle]` | `strdl.set_visual(bool)` / `strdl.toggle_visual()` | Enable, disable, or toggle inline image frames; eval is audio-only while off and disabling clears images. |
| `:StrdlVisualStop [source]` | `strdl.visual.stop(opts)` | Retired compatibility no-op; prints image-only guidance. |
| — | `strdl.visual.status()` | Report `{ enable, backend, session, image }` for the inline image path. |
| `:StrdlVisualSummary` | `strdl.visual.summary(opts)` | Retired compatibility no-op; returns guidance text, no event summary. |
| `:StrdlVisualSnapshot [path]` | `strdl.visual.snapshot(opts)` | Retired compatibility no-op; no PNG is written. |
| — | `strdl.visual.visibility(opts)` | Retired compatibility no-op; no managed window exists. |
| `:StrdlExportWav [path] [k=v ...]` | `strdl.export_wav({ path?, session?, cps?, begin?, end?, sample_rate? })` | Render the active pattern to a local WAV with optional bounded render knobs and reinitialize audio. |
| `:StrdlExportPng [path]` | `strdl.export_png({ path?, source?, window? })` | Write a helper-side PNG snapshot for `draw`/`hydra`. |
| `:StrdlExportEvents [path]` | `strdl.export_events({ path?, session? })` | Write redacted structured events as local JSONL. |
| `:StrdlConfigureOsc on\|off [host] [port]` | `strdl.configure_osc({ enable?, host?, port? })` | Opt in/out of OSC output; disabled by default. |
| `:StrdlConfigureMidi on\|off` | `strdl.configure_midi({ enable? })` | Opt in/out of WebMIDI access; disabled by default. |
| `:StrdlMcpLookup <query> [k=v ...]` | `strdl.mcp_lookup(opts, callback)` / `strdl.mcp.lookup` | Read-only Strudel docs lookup through the opt-in MCP client; no buffer is read or written. |
| `:StrdlMcpInspect <source>` | `strdl.mcp_inspect(opts, callback)` / `strdl.mcp.inspect` | Read-only structural parse of source text through the opt-in MCP client. |
| — | `strdl.mcp.stop()` / `strdl.mcp.status()` | Stop the lazily started MCP process or inspect client state. |
| `:StrdlPerf` | `strdl.perf()` | Show advisory eval/frame budgets, counters, and queue depths. |
| `:StrdlTutorial` | `strdl.tutorial()` | Open the offline command and shortcut cheatsheet buffer. |
| `:StrdlSnippets [filter]` / `:Telescope strdl snippets` | `strdl.snippets.pick()` | Browse snippets; picking never auto-evaluates. |
| — | `strdl.snippets.available()` | List discovered snippets and metadata. |
| — | `strdl.snippets.register_dirs(dirs)` | Register snippet directories at runtime. |
| `:StrdlSamples [filter]` / `:Telescope strdl samples` | `strdl.samples('all:', opts)` | Browse local samples followed by virtual network-map, snippet and reference rows; browsing never fetches or auto-evaluates. The `strdl.samples('local:', opts)` API stays files-only. |
| — | `strdl.samples_available(opts)` | List deterministic local sample entries. |
| `:StrdlVoices [insert|swap|preview] [filter]` | `strdl.voices(opts)` | Browse 1,059 offline name-only `s("...")` handles from the pinned LSP snapshot in a rounded fuzzy float; cursor-derived default action, `<Tab>` cycles actions, no evaluation, fetch or audio grant (ADR-0103). |
| — | `strdl.workspace.accept_external(path)` / `strdl.workspace.trust(path)` | Explicitly accept an external path for the current session. |
| — | `strdl.workspace.reload()` / `strdl.workspace.state()` | Reload project data or inspect recents/favorites and storage state. |
| `:StrdlLogs` | `strdl.logs()` | Open structured runtime logs/errors. |
| `:StrdlInfo` | `strdl.show_info()` | Show session, LSP, parser, visual, and runtime status. |
| — | `strdl.info()` | Return the combined status snapshot. |
| — | `strdl.muted()` / `strdl.auto_eval_enabled()` | Query mute and auto-eval state. |
| — | `strdl.toggle_visual()` | Toggle inline image frames (used by `<leader>sv`); eval is audio-only while off. |
| — | `strdl.checkhealth()` | Run `:checkhealth strdl` programmatically. |
| — | `strdl.on_filetype(bufnr)` | Run the filetype setup hook for a buffer. |
| — | `strdl.status()` | Machine-readable current status snapshot. |
| `:StrdlHistory` | `strdl.history()` | Open bounded eval history. |
| `:StrdlRestartLsp` | `strdl.restart_lsp()` | Restart the language server. |
| `:StrdlToggleAutoEval` | `strdl.toggle_auto_eval()` | Toggle opt-in auto-eval. |
| — | `strdl.sessions()` | Experimental session listing until multi-session lands. |
| `:StrdlDiagnostics mute|unmute|toggle` | `strdl.diagnostics(action)` | Control diagnostic display without stopping the server. |
| `:StrdlHealth` (alias of `:checkhealth strdl`) | `strdl.health()`, `strdl.health_report()` | Run health checks / export a health report. |
| — | `strdl.setup(opts)` | Configure the plugin once at startup. |
| `:StrdlBootstrap` | `strdl.bootstrap()` | One-step opt-in install of missing pinned LSP, parser and helper dependencies after confirmation. |
| `:StrdlSlider` | `strdl.toggle_slider()`, `strdl.set_slider()` | Toggle inline live slider controls (ADR-0070). |

Autocommands implemented: `StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`,
`StrdlLog`, `StrdlStatusChanged`, with stable payload schemas and a documented
status schema in Vim help. Runtime-emitted `StrdlStatusChanged` payloads carry a
`reason` alongside the existing `version = 'strdl/1'` field; see
[section 9.4.1](#941-status-events-and-reconnect-reasons). `visual_image` events
are delivered through provider callbacks rather than user autocommands; the
helper's `native` stream is transport-only. See ADR 0015 (eval/API) and
[ADR-0041](docs/adr/0041-image-only-inline-visuals.md) (image-only visuals).

## 8. Keybindings

Plugin commands use leader-based defaults. LSP navigation follows the
conventional Neovim bindings: the plugin adds `K` (hover) and `gd` (definition)
as buffer-local, capability-gated mappings, while Neovim 0.11+ already provides
`grr`, `grn`, `gra`, `gO`, and insert-mode `<C-s>`. The leader LSP mappings are
kept as aliases.

| Mode | Mapping | Action |
| --- | --- | --- |
| Normal/Visual | `<leader>se` | Evaluate scope `auto` or visual selection. |
| Normal | `<leader>sE` | Evaluate whole buffer. |
| Normal | `<leader>sS` | Stop scheduler. |
| Normal | `<leader>sH` | Hardened panic (cancel queued/auto eval, stop, hush, mute). |
| Normal | `<leader>st` | Prefill `:StrdlTempo ` on the command line; no modal `input()` prompt. |
| Normal | `<leader>sm` | Toggle mute. |
| Normal | `<leader>sd` | Toggle diagnostics display. |
| Normal | `<leader>sa` | Toggle auto-eval. |
| Normal | `<leader>sv` | Toggle visual output. |
| Normal | `<leader>sn` | Browse snippets (Telescope or fallback). |
| Normal | `<leader>sb` | Open and focus the sidebar (refresh it when already open). |
| Normal (capability-gated) | `K`, `gd` | Standard LSP hover and definition mappings added by the plugin. |
| Normal | `grr`, `grn`, `gra`, `gO` | References, rename, code action, document symbols (Neovim built-ins). |
| Normal (capability-gated) | `<leader>sh`, `<leader>si`, `<leader>sr`, `<leader>sc` | Hover, signature help, rename, code action (aliases). |
| Normal (capability-gated) | `<leader>sy`, `<leader>sY`, `<leader>sx`, `<leader>sF` | Document/workspace symbols, document highlight, format. |
| Normal (capability-gated) | `<leader>sci`, `<leader>sco` | Incoming/outgoing calls. |
| Insert | `<C-s>` | Signature help (Neovim default). |
| Insert | `<C-x><C-o>` | Omnifunc completion (Neovim default). |

Do not map `gr` alone; use Neovim's default `grr` for references. The plugin
does not override `gra`, `gri`, `grn`, `grt`, `grx`, or `gO`. `K` is
intentionally mapped to hover by default; disable it with
`keymaps.enable = false`. Optional `ic` / `ac` comment text objects are proposed
for onboarding, not enabled by default.

## 9. Detailed behavior

### 9.1 Buffer setup and Tree-sitter

- Register `.strudel` and `.strdl` to filetype `strudel`.
- Register language `strudel` for both filetypes and start highlighting with
  `vim.treesitter.start()`.
- The grammar is syntax-only and ABI 15. Mini-notation is opaque string content;
  no injection query reparses it.
- Upstream provides exactly two query files. Map these captures explicitly:
  - Highlights: `@keyword`, `@punctuation.delimiter`, `@punctuation.bracket`,
    `@operator`, `@string`, `@number`, `@comment`, `@variable`,
    `@variable.parameter`, `@function.declaration`, `@function.call`,
    `@function.method`, `@property`, `@expression`, `@constructor`, `@label`.
  - Locals: `@local.scope`, `@local.definition.var`,
    `@local.definition.function`, `@local.definition.parameter`,
    `@local.reference`.
- `@local.reference` is a blanket syntactic capture, not proof of a read; never
  use it for rename or definition.
- `@function.method` captures whole member expressions and ranges can overlap;
  define capture priorities and verify with `:Inspect`.
- Use core `vim.treesitter.foldexpr` for folds; use LSP folding only if
  explicitly configured.
- Use Neovim incremental selection (`an`, `in`, `[n`, `]n`) to grow an eval
  target.
- Default `commentstring = '//'`; `/* ... */` and `--` comments are also
  accepted by the grammar and may be configured explicitly.
- Guard structure-sensitive actions with `TSNode:has_error()`; incomplete input
  can yield `ERROR` /`MISSING` nodes and some malformed constructs cascade.
- Leave regex syntax on when needed by user configuration.

### 9.2 LSP integration

- Launch `strudel-lsp-server@1.9.4` over **stdio only**; there is no packaged
  TCP mode.
- Health check requires Node `^24 || ^26` and npm `>=11 <12`.
- Resolve one client per plugin-chosen root; the server does not define root
  markers.
- Published v1 advertises: incremental sync, completion (`.` trigger, resolve),
  hover, signature help (`(` and `,` triggers), definition, references, document
  highlight, call hierarchy, document/workspace symbols (with resolve), rename
  (prepare), formatting + range formatting, folding, selection ranges, inlay
  hints (off by default), semantic tokens, and code actions (`quickfix`,
  `refactor.inline`, `refactor.extract`).
- Do **not** rely on declaration, type definition, implementation, document
  links, colors, code lens, linked editing, inline values, on-type formatting,
  monikers, or pull diagnostics. Pull diagnostics and semantic-token range/delta
  exist as additive negotiated server features since `1.1.0` (server
  ADR-138/198), but this plugin does not request or depend on them.
- Semantic-token legend is limited to types `function`, `method`, `variable`,
  `parameter`, `number`, `operator` and modifiers `declaration`,
  `defaultLibrary`. Deprecation appears in completion/hover metadata, not as a
  v1 semantic modifier.
- Enable built-in completion with `autotrigger`; avoid `preselect`.
- Provide mappings only for methods the server actually advertises via
  `client:supports_method()`.
- Sync `workspace/didChangeConfiguration` when settings change.
- No LSP command ID exists for eval/hush; runtime control is entirely
  client-side.

### 9.3 Diagnostics

Server diagnostics are deliberately conservative: no cascading syntax errors, no
semantic conclusions while syntax is invalid, and no unresolved-value
diagnostics.

Exact configurable codes and provider defaults:

| Code | Default | Behavior |
| --- | --- | --- |
| `syntax-error` | `warning` | Outermost non-empty error nodes only. |
| `unknown-global` | `information` | Unresolved call only when syntax tree is clean. |
| `unknown-pattern-method` | `information` | Unresolved method only when syntax tree is clean. |
| `empty-group` | `warning` | Mini-notation structural fault. |
| `unmatched-close` | `warning` | Mini-notation structural fault. |
| `mismatched-close` | `warning` | Mini-notation structural fault. |
| `empty-step` | `warning` | Mini-notation structural fault. |

Rules:

- Values are `error`, `warning`, `information`, `hint`, or `off`. `off` also
  suppresses the derived quick fix.
- `diagnostics.enabled = false` suppresses all diagnostics.
- Quick fixes exist only for the four mini-notation structural codes.
- Do not update diagnostics in insert mode by default; prefer current-line
  virtual text.
- Never auto-format on save or eval.
- Provide an instant mute toggle that hides diagnostics without stopping the
  server.
- Do not expect an `unknown-sample` diagnostic; sample names are open and
  runtime-dependent.

### 9.4 Headless runtime engine

The runtime is a **hidden browser process owned by the plugin**, not a window
the performer must open. A local Node helper launches Chromium headlessly, loads
a bundled Strudel page (or an explicitly configured URL), and exposes a
JSON-lines protocol over stdio.

The bundled page registers the published Strudel sample maps over HTTP GETs at
engine startup (ADR-0031) and lets the browser fetch sample files on demand, so
sample-based patterns work alongside synth sounds. No sample files are vendored,
and no composition text, frames, or telemetry are sent externally. Required
gating tests remain offline and deterministic.

Provider interface (WP3 core):

```lua
{
  name = 'headless',
  hello = function(callback) end,
  consent = function(opts, callback) end,
  connect = function(opts, callback) end,
  disconnect = function(callback) end,
  evaluate = function(code, meta, callback) end, -- repl.evaluate()
  stop = function(callback) end,
  pause = function(callback) end,
  hush = function(callback) end,
  tempo = function(bpm, callback) end,
  mute = function(state, callback) end,
  logs = function(callback) end,
  subscribe_events = function(callback) end, -- unsubscribe function
  quit = function(callback) end,
  status = function() end,
}
```

Provider methods are plain functions: arguments come first and an `err, result`
callback is last. There is no `get_code` /`set_code` mirror path and no hidden
synced buffer; every eval carries its code and authoritative `bufnr`. WP3 covers
its core surface only. The helper also retains `configure_visual`,
`start_visual`, `stop_visual`, `visual.visibility` (alias `visual_visibility`),
`visual_status`, and `visual.snapshot` as transport/export internals, not a
Neovim renderer (ADR-0041); WP11 adds `export.wav`, `export.png`,
`export.events`, `osc.configure`, and `midi.configure`. None of these are WP3
DONE criteria. See [`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md).

Requirements:

- Default provider is `headless`; `custom` and `noop` remain available. A
  browser-attach provider is deferred and is not required for first release.
- Use a bundled local page based on `@strudel/web` (or `@strudel/repl`) so no
  public site is required. `runtime.engine.url` may override this for advanced
  users.
- Launch Chromium with `--headless` and a remote-debugging port. No visible
  window is created in normal use. `connect` must fail with `engine_unavailable`
  if the bundled page does not produce a usable mirror; a placeholder
  "unavailable" mirror must not be treated as ready.
- Evaluate through the page's Strudel transpiler path: the helper calls
  `window.strudelMirror.evaluate({ code, meta })` for every scope, and the
  bundled page applies the transpiler and
  `repl.evaluate(code, autostart, shouldHush)` internally. Never call raw
  `Function()` from the plugin.
- Web Audio via `superdough` runs inside the hidden page. Audio output must be
  routed to the configured system output device; the validated knobs
  `maxPolyphony`, `multiChannelOrbits`, `audioDeviceName`, and `disableWorklets`
  (Lua `max_polyphony`, `multi_channel_orbits`, `audio_device_name`,
  `disable_worklets`) are forwarded by the headless provider, applied only when
  the handshake reports `@strudel/web` 1.3.0 or newer, and ignored safely by
  providers without audio support. `max_polyphony`, `multi_channel_orbits` and
  `audio_device_name` are also session-only sidebar-editable paths; a change
  reaches the engine on the next `hello` /`connect`, never an already connected
  session. The `audio_device_name` row opens a local float picker: the plugin
  enumerates system outputs asynchronously with read-only OS commands (`pactl
  list sinks`, then `aplay -l` on Linux; `system_profiler SPAudioDataType` on
  macOS) and never starts the browser or contacts a network to build the list.
  The picker is a normal-mode list navigated with `j` /`k`, arrows and the mouse
  (long lists scroll with the cursor); `i` opens a filter row for incremental
  typing. It offers `Default` to clear the override and accepts a typed name for
  sinks the probe misses. The web REPL's other settings stay outside the
  protocol: browser editor/UI settings map to Neovim equivalents or read-only
  sidebar rows; see the ADR-0043 amendment.
- **Consent:** `autoplay_gesture = false` means never simulate a gesture;
  `'prompt'` asks on first audio start. `:StrdlEnableAudio` /
  `strdl.grant_autoplay()` grant consent for the current session only, and the
  helper enforces consent independently. Health reports `not granted`,
  `prompt configured`, or `granted`. No persistent grant and no browser-profile
  persistence by default. See
  [ADR 0012](docs/adr/0012-explicit-autoplay-consent.md) (consent).
- **Versioning:** every envelope is `strdl/1`. The handshake reports helper
  version, protocol version, bundled `@strudel` package versions, Chromium
  version, and capabilities; a protocol mismatch fails with an actionable health
  message. Local package metadata and the configured/discovered Chromium
  executable are resolved at handshake time; when a value cannot be resolved it
  stays `unavailable` /`unknown` and `:checkhealth strdl` warns explicitly.
  After a successful start, `:checkhealth strdl` prints the entire negotiated
  handshake (all five fields) with capability values, and
  `strdl.health_report()` includes it alongside perf counters and versioned
  status/event schemas; before handshake, values are reported as unavailable
  rather than guessed. Release docs pin the helper and bundled packages from
  `runtime-helper/package-lock.json`, and must not invent exact numbers. See
  [ADR 0013](docs/adr/0013-versioned-helper-protocol.md) (protocol/stability).
- Read errors from `window.strudelMirror.repl.state.evalError`; promote this
  bridge to the first eval milestone. The hidden page dispatches structured
  `strudel.log` DOM custom events from its bounded log buffer, and the helper
  bridges them to versioned `StrdlLog` events.
- Structured logs carry level, source, timestamp, and redaction; rate-limit
  identical messages and keep bounded history. Never log full compositions or
  base64 frames by default (`debug.include_code = false`).
- Control requests are strictly ordered; at most one eval is in flight and
  backpressure is applied rather than growing an unbounded queue.
- Async only, bounded timeouts, no synchronous waits.
- State machine:
  `absent -> starting -> handshake -> ready -> evaluating -> ready`, with
  `connecting` used during reconnect and `error` /`disconnected` transitions.
- With `runtime.reconnect = true`, recover from an **unexpected helper exit**
  using bounded internal exponential backoff: re-run the handshake and reattach
  the engine on the replacement helper. There is no new public config key for
  the delay or attempt cap; explicit disconnect, quit, and `VimLeavePre` cleanup
  never trigger a retry.
- Coalesce pending evals with `in_flight = 'latest'`; latest manual eval
  supersedes queued work.
- If disconnected, do not silently drop user-triggered eval: warn non-modally
  and record a failed history entry.
- Runtime errors appear in quickfix/scratch and the statusline, never as a
  blocking modal.

**Implementation status:** WP3 implements the versioned protocol, session state
machine, consent gate, latest-wins eval queue, structured log/error bridge, and
`custom` /`noop` fallbacks. The WP3 hardening increment adds bounded
reconnect/backoff, reason-bearing status/log events, full handshake output in
`:checkhealth`, and helper-side reattach after disconnect. The audit increment
also makes an unavailable engine fail `connect`, bridges `strudel.log` DOM
events, resolves the Chromium version at handshake time, and warns on unresolved
handshake values. The hidden-Chromium path is not exercised by required gating
tests, but the opt-in smoke passed handshake, connect, evaluate, and quit with
pinned local packages, so WP3 is DONE. WP4 implemented the original
deterministic visual core and fake-based tests; its window/text contracts are
superseded by ADR-0041, and the current gate is image-only. WP5 implements
deterministic eval composition/safety/history, refresh-only auto-eval
cancellation, versioned eval autocommands, eval marks, log display, canonical
API, and thin commands; opt-in real evaluation/control verification and advisory
latency/fps measurement passed, onboarding UX is WP12, so WP5 is DONE. Hydra
assets are vendored locally for the hidden engine with opt-in inline and
background presentation (ADR-0057/0060); WP9 is DONE historically with its
visual/window contracts superseded
by ADR-0041; WP11's deterministic export/OSC/MIDI layer is implemented with
local fakes and no implicit external I/O. See
[`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md).

#### 9.4.1 Status events and reconnect reasons

`runtime.reconnect = true` enables **bounded internal exponential backoff**
after an
**unexpected helper exit** only. Explicit `:StrdlDisconnect`, `:StrdlQuit`, and
`VimLeavePre` cleanup never schedule a retry. Each retry starts a fresh helper,
re-runs the `strdl/1` handshake, and reattaches the engine; both the delay and
attempt count are capped internally, with no new public config key. After an
intentional disconnect, the helper keeps its engine and the next `connect`
reattaches it instead of launching another Chromium.

Runtime-emitted `StrdlStatusChanged` payloads keep the existing fields and add a
`reason` while retaining `version = 'strdl/1'`:

```lua
{ component = 'runtime', state = '<runtime state>', previous = '<previous state>',
  session = 'default', provider = 'headless', reason = 'reconnect_attempt',
  version = 'strdl/1' }
```

Stable reasons: `helper_exit`, `reconnect_attempt`, `reconnected`,
`reconnect_retry`, `reconnect_exhausted`, `handshake_failed`,
`protocol_version_mismatch`, `connect_failed`, `protocol_error`,
`consent_granted`, `consent_denied`, and `eval_rejected`. A matching structured
`StrdlLog` entry accompanies each transition with the same reason in
`data.reason`. Protocol
errors are reported by code and message only: payload data, composition text,
and base64 frames are never copied into status, logs, or health output.

#### 9.4.2 Session lifecycle and ownership

- The default session is named `default`; `runtime.default_session` sets its
  proposed name.
- `:StrdlStart` creates and owns the helper plus hidden Chromium, performs the
  `strdl/1` handshake, and reaches `ready` **without starting audio**.
- `:StrdlQuit` stops the scheduler, clears inline image placements, and kills
  only the processes the plugin owns.
- `:StrdlConnect` attaches the Lua transport to an already-running helper or a
  custom provider; `:StrdlDisconnect` detaches the transport without killing
  that process.
- There is no hidden synced buffer: eval messages carry an explicit `bufnr`, so
  multi-buffer sets do not depend on buffer-switch synchronization.
- A `VimLeavePre` handler performs the same cleanup as `:StrdlQuit`; no helper
  or Chromium process is left orphaned.
- Named sessions are implemented through
  `strdl.session.list/get/start/quit/save/load`; `strdl.sessions()` remains an
  experimental listing. See
  [ADR 0014](docs/adr/0014-session-lifecycle-and-cleanup.md) (sessions).

### 9.5 Evaluation

Strudel's own editor evaluates the **entire document**. Replacing a pattern
while the scheduler runs does not reset the clock; the next tick uses the new
pattern.

Eval scopes:

- `buffer`: send the full buffer via the canonical whole-document path. This is
  the default for bare `:StrdlEval` and `strdl.eval()`.
- `node`: smallest meaningful Tree-sitter ancestor (top-level declaration, call,
  or assignment).
- `line`: current line.
- `selection`: current visual selection.
- `auto`: selection if visual, else `node`, falling back to `line`. This remains
  the `<leader>se` mapping.
- Both the command and API accept a target `bufnr`; the API form is
  `strdl.eval({ scope = 'buffer', bufnr = nil })`.

Fragment composition:

- `fragment_context = 'none'`: send only the target text.
- `fragment_context = 'definitions'`: include top-level `const`
  /`let`/`function`/`import` declarations from the buffer, then the target. This
  is the default.
- `fragment_context = 'full'`: send the whole document but treat the target as
  the active expression.
- Use `should_hush = false` for fragments so named `$:` patterns are not wiped;
  use `true` for whole-buffer replacement.
- Preserve `$:` labels and avoid duplicate declarations when composing
  fragments.
- If a fragment cannot be composed reliably, fall back to whole-buffer
  evaluation and tell the user.

Safety:

- Unless disabled, refuse eval when the target contains a Tree-sitter `ERROR` or
  missing node.
- Account for remaining grammar gaps: object shorthand, object destructuring,
  rest/spread arguments, default imports, regex literals, and mini-notation
  internals can produce false errors. Parser 3.0.2 closes the former `%`,
  `&&` /`||`, `??`, `?.`, and non-ASCII identifier gaps. Allow an explicit
  override.
- Refuse code larger than `safety.max_code_bytes`.
- Show a brief non-modal warning on refusal; never mutate the buffer.
- Record every attempt with timestamp, range, `bufnr`, provider, success,
  latency, and error, bounded by `runtime.history.max_entries = 200`.
- Tempo mapping prefills `:StrdlTempo {bpm}` on the command line; no modal
  `input()` prompt interrupts a set.

Evaluation policy implemented in the WP5 core:

- `runtime.eval.auto_eval_mode = 'refresh_only'` by default: auto-eval may
  refresh an already-running set but may not start one. A skipped not-started
  eval emits a non-modal notice and a structured log. `'autostart'` is accepted
  but still cannot start a set from auto-eval. Manual eval honors
  `runtime.eval.autostart`.
- `runtime.eval.in_flight = 'latest'`: a newer manual eval supersedes queued
  work; evals never run concurrently, and control requests keep strict order.
- Auto-eval is cancelled on `BufLeave`, `FocusLost`, panic, stop, quit,
  disconnect, and eval error. Panic also cancels queued work before
  stop/hush/mute.
- `runtime.eval.should_hush` is unchanged: `buffer = true`, `fragment = false`.
- `runtime.performance` exposes `eval_budget_ms = 16`, `frame_budget_ms = 4`,
  and `track_metrics = true`; `strdl.perf()` / `:StrdlPerf` report those
  advisory budgets plus bounded eval/frame/event/control counters, duration
  sample counts, queue depths, and local history/log totals.
  `make perf-advisory` records local median/p95 timing and frame-throughput fps
  from fakes, `make real-engine-perf` verifies real hidden-engine frame bursts,
  heavier evaluation, and bounded helper counters, and
  `make real-engine-controls` verifies real no-autostart evaluation, stop
  cancellation, and the panic control sequence as described in
  `docs/TEST_PLAN.md`. No metric is sent externally.
- `state.evalError` from the runtime is surfaced through `StrdlRuntimeError` and
  structured logs. See
  [ADR 0015](docs/adr/0015-evaluation-policy-and-api-parity.md) (eval/API).

Visual feedback implemented in the WP5 core:

- A temporary extmark covers the evaluated range when `ui.eval_marks` is
  enabled; it is removed on completion and after `ui.eval_mark_ttl_ms`.
- The statusline component reports state, provider, in-flight eval, audio
  consent, and the optional `visual:image` token. The fuller token format with
  LSP state, eval latency, and frame counters is implemented in WP12; its exact
  format is documented in Vim help.
- Evaluation never mutates the buffer, and extmark placement restores the saved
  view.

### 9.6 Mini-notation assistance

The grammar treats mini-notation as opaque strings, and the LSP provides the
semantics. The plugin should:

- Detect when the cursor is inside a string literal passed to a Strudel pattern
  function.
- Trigger LSP completion and hover there.
- Use source-local literal `samples({...})` keys, pinned catalog samples, note
  names, and scale type names as provided by the server.
- Trigger operator completion only on a pinned operator token; do not add new
  trigger characters.
- Treat `$:` only as a static `activePattern` marker from document
  symbols/hover; do not claim mute/solo/runtime state.
- Support untagged, substitution-free backticks like double-quoted mini
  arguments; leave `${...}` as JavaScript.
- Add targeted highlight support for mini strings without interpreting their
  contents.

### 9.7 Imports and workspace

- Prefer `.strudel` for files participating in cross-file LSP features; the
  server scans only `.strudel` files on demand.
- Defaults are bounded: max 500 files, 1,000,000 bytes/file, depth 12; symlinks,
  dot directories, `node_modules`, `dist`, `coverage`, `client`, `server`,
  `.git`, `.vscode`, unsafe names, outside-root paths, unreadable files, and
  oversized files are skipped.
- Open buffers override scanned disk contents.
- Import-path completion offers `./` and `../` `.strudel` candidates inside
  explicit import strings.
- Cross-file definition/references require explicit relative `.strudel` imports
  and verified exported declarations. Use double quotes for reliable navigation.
- Workspace symbols use case-insensitive subsequence matching and bounded
  results; range resolution depends on client `workspace.symbol.resolveSupport`.
- Do not build a separate persistent index or watcher.
- A project-local `.strdl/config.json` is loaded as data only (`snippet_dirs`,
  `sample_root`, and numeric `audio` knobs); it never executes Lua. Precedence
  is explicit `setup()` options > project config > defaults. Unsupported
  versions are ignored non-fatally; executable-style or unknown keys are
  rejected with structured logs. Project-supplied roots do not grant trust by
  themselves. See [ADR 0018](docs/adr/0018-project-config-and-snippet-trust.md)
  (workspace/snippet trust).
- Workspace state is scoped to the detected project root and written under
  `stdpath('data')/strdl/workspace/` with `workspace.store_state = false` as the
  explicit opt-out. Recents are capped at 20 and favorites at 100; the state
  payload is versioned and incompatible payloads are ignored without blocking
  startup.

### 9.8 Visual output

Visuals are image-only inline placements under
[ADR-0041](docs/adr/0041-image-only-inline-visuals.md). There are no visual
windows, layouts, source selectors, ASCII/native renderers, geometry frames,
visual summaries, or visual snapshots. The only visual event is `visual_image`;
its field contract is owned by
[`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md).

**Inline image path:**

- On `StrdlEvalPost`, the plugin detects graphics calls in the evaluated code
  (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`,
  plugin-specific `_animate`) and records their source rows. It then ensures the
  helper's transport pump is running.
- The hidden page calls the pinned `@strudel/draw` painters on real offscreen 2D
  canvases and emits `visual_image` with a local PNG `path`, `widget_type`,
  optional `seq`, `width`, `height`, and `source = 'canvas'`. No pixel bytes or
  remote URLs cross `strdl/1`; paths and dimensions are bounded by the helper.
- `vim.ui.img` places each PNG inline under the matching source row, or as a
  window-sized negative-z background for full-window/Hydra frames. The source
  buffer is never mutated and no floating/split/buffer/focus window is opened.
- `visual.image.fps` and `visual.image.max_frame_bytes` bound capture and
  transport cost. `editor.runtime_visual` is the image-only inline switch.
- An unavailable `vim.ui.img` backend (Neovim 0.11/0.12), a non-`vim.ui.img`
  `visual.inline.image_backend`, or a failed render produces one non-modal
  notice per session and zero visuals. There is no ASCII/text fallback, and
  audio evaluation is unaffected.

**Transport-only native stream:**

- The helper keeps the `native` source and its visual control methods as an
  event pump that drives `visual_image` emission. Advertised `visual_sources`
  /`layouts` capabilities are retained for protocol compatibility only; they are
  not a renderer contract. No pattern text is rendered in Neovim.

**Retired surfaces:**

- `:StrdlVisual on|off|toggle` controls inline image frames; evaluation is
  audio-only while visuals are off and disabling clears images.
  `strdl.set_visual(bool)` and `strdl.toggle_visual()` are the API equivalents.
  `:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` remain
  as compatibility no-ops that print guidance;
  `strdl.visual.show/stop/summary/snapshot/visibility` are retired the same way.
  `strdl.visual.status()` reports `{ enable, backend, session, image }`.
- Inline image placements are cleared on stop, disconnect, `:StrdlQuit`, and
  `VimLeavePre`. No windows or buffers need cleanup.
- Event arrival is delivered through provider callbacks with bounded metadata;
  payload bytes are not echoed into messages or logs. Historical visual
  decisions are preserved in ADR-0009/0010/0016/0033/0034/0035/0036/0038 and
  superseded by ADR-0041.

### 9.9 Snippets and Telescope

- A bundled library of short patterns adapted from the official Strudel docs is
  discovered by default from the plugin's `snippets/` directory. Those files are
  plugin data, need no trust grant, use stable `snippet:builtin/<relative-path>`
  ids, carry a `// Source:` provenance comment, and can be hidden with
  `snippets.builtin = false`. Entries that load official sample maps from URLs
  are tagged `network`; picking never fetches or evaluates. See
  [ADR 0051](docs/adr/0051-builtin-official-docs-snippets.md).
- Every distinct example in the bundled offline reference dataset becomes a
  virtual picker row with a stable `snippet:reference/<method>-<index>` id, the
  method description, category/tags and prepared lines. Reference rows are
  plugin data: no file is written, no trust grant is needed, and
  `snippets.builtin = false` hides them with the curated files. Filters search
  metadata and example code. See
  [ADR 0052](docs/adr/0052-reference-examples-in-snippet-picker.md).
- Snippet directories are configurable via `snippets.dirs`; discovery is
  deterministic (sorted paths) and only `.strudel` / `.strdl` files are listed
  by default.
- Optional `// @strdl title|tags|description` metadata is parsed for display;
  `-- @strdl` is accepted as a compatibility alias. Files without metadata use
  the filename as the display name. Entries use stable
  `snippet:<workspace-relative>` ids.
- The plugin registers a Telescope extension named `strdl` when `telescope.nvim`
  is present, exposing `:Telescope strdl snippets` and
  `:Telescope strdl samples`.
- Without Telescope, `:StrdlSnippets` first chooses an action, then chooses a
  snippet with `vim.ui.select` over the same file list. Telescope uses `<CR>`
  for the default action, `<C-i>` for insert, and `<C-p>` for preview; all paths
  call the same `strdl.snippets` implementation.
- The picker preview is syntax-highlighted using the canonical `strudel`
  filetype.
- Pick actions:
  - Default (`<CR>`, `new_buffer`): load the snippet into a **new** `.strudel`
    buffer with filetype setup, Tree-sitter query registration, and LSP attach
    where available. Active highlighting depends on the pinned parser being
    installed.
  - Secondary (`<C-i>`, `insert_at_cursor`): insert snippet contents at the
    cursor as one undoable change and move the cursor to the end of the inserted
    text.
  - Secondary (`<C-p>`, `preview_only`): preview only, leaving the current
    buffer untouched.
- Picking a snippet never evaluates it automatically.
- Snippet paths are resolved and validated before reading. In `deny` mode new
  external paths are refused and cannot be newly accepted, though roots accepted
  before switching modes remain trusted for the session. `warn` mode requires
  `strdl.workspace.accept_external(path)`; `allow` mode accepts them by
  configuration. Accepting a directory also accepts files beneath it; symlinks
  resolve before trust comparison. Recents/favorites are bounded and stored
  under `stdpath('data')` unless opted out. See
  [ADR 0018](docs/adr/0018-project-config-and-snippet-trust.md)
  (workspace/snippet trust).
- `:StrdlSamples [filter]`, `strdl.samples('all:', opts)` and the `strdl`
  Telescope `samples` export browse trusted local audio files under
  `workspace.sample_root` (stable `sample:<workspace-relative>` ids) followed by
  virtual rows for the runtime's network sample maps, sample-focused shipped
  snippets and sample-tagged offline reference examples. Virtual rows need no
  trust grant; the shared `strdl.sample_maps.NETWORK` table is the single source
  for the sidebar and picker. `strdl.samples('local:', opts)` and
  `strdl.samples_available(opts)` retain the local-files-only contract. Browsing
  never fetches or evaluates; evaluating a network-map row may fetch audio and
  is explicit. See [ADR 0053](docs/adr/0053-unified-sample-picker.md).
- Local samples are discovered recursively under `workspace.sample_root`, use
  stable `sample:<workspace-relative>` ids, and are exposed through the
  local-only source above. Sample entries carry a relative reference for
  preview/pick and never fetch remotely or evaluate automatically.

## 10. Health checks

`:checkhealth strdl` must report:

- Neovim version and `vim.treesitter.language_version` compatibility with ABI
  15.
- Parser availability for `strudel`, including path and version where
  discoverable.
- Query availability and load status for `highlights.scm` and `locals.scm`.
- Node/npm versions as reported locally; the published server requires Node
  `^24 || ^26` and npm `>=11 <12`, Node 24 is the CI baseline, and Node 26 is
  accepted/opt-in. Health reports detected versions rather than enforcing the
  range itself.
- `strudel-lsp-server@1.9.4` executable path and version, and LSP attach status
  for the current buffer.
- Config schema version (`config_version = 1`), protocol version (`strdl/1`),
  helper release, bundled `@strudel` package versions from the lockfile,
  Chromium version, and handshake capabilities.
- Headless engine status: helper file presence, hidden Chromium executable
  candidates, runtime state, and last error. It does not probe CDP reachability
  or page load directly.
- Autoplay consent state as `not granted`, `prompt configured`, or `granted`;
  consent is per session.
- Visual status: configured `visual.inline.image_backend`, `vim.ui.img`
  availability/guidance, and a clear statement that no text fallback or visual
  window exists. Removed visual keys are ignored with warnings at setup, not
  reported individually by health.
- Performance metrics (`eval_budget_ms`, `frame_budget_ms`) from `strdl.perf()`
  when metrics tracking is enabled.
- Telescope availability and snippet directory validity, including project
  config precedence and trust warnings.
- Settings conflicts with other plugins (completion, diagnostics, semantic
  tokens, image rendering).
- The exportable `strdl.health_report()` returns local JSON with schema
  `strdl/health_report/1`, including these checks, perf counters, and versioned
  status/event schemas; `:StrdlHealth` is an alias of `:checkhealth strdl`.

## 11. Testing strategy

- Headless Neovim tests for setup, `config_version` validation/migration,
  filetype detection, keymaps, canonical commands/API, and optional-dependency
  detection.
- Tree-sitter query tests against a fixture corpus covering all 16 highlight
  captures, all 5 locals captures, error-recovery cases, and known syntax gaps.
- Fake LSP server tests for capability gating, exact settings shape, diagnostics
  behavior, mini-notation requests, and settings republishing.
- Fake helper tests for `strdl/1` framing, handshake fields, version mismatch
  handling, consent enforcement, connect/disconnect ownership, and `VimLeavePre`
  cleanup with no orphan processes.
- Fake headless engine tests for connect/reconnect, `repl.evaluate` argument
  composition, stop/pause/hush/tempo, log events, eval errors, strict ordering,
  and latest-only coalescing.
- Eval-policy tests in `tests/unit/eval_spec.lua` cover no-argument `buffer`,
  explicit `bufnr`, `refresh_only` skip notices, cancellation on `BufLeave`
  /`FocusLost`/stop/error, autostart refusal, and the bounded history path;
  API/command parity is in `tests/unit/api_spec.lua`.
- Image-only visual tests cover widget detection, `visual_image` fast-event
  scheduling, successful inline image placement, no text extmarks, failed render
  or unavailable `vim.ui.img` producing one notice and zero visuals, and
  per-widget cleanup. Helper tests cover bounded local PNG paths. The opt-in
  real inline check verifies real canvas PNG frames including `_animate`.
- Text-renderer, window, layout, backend-fallback, snapshot, summary, and
  geometry test files were removed with ADR-0041; no required gate expects text
  pattern output.
- Picker parity tests asserting Telescope and `vim.ui.select` expose the same
  `<CR>` /`load`, `<C-i>` /`insert`, `<C-p>` /`preview` actions, with no
  auto-eval on pick.
- Fragment-composition tests proving declarations are included, `$:` labels are
  preserved, and no duplicate declarations are emitted.
- A first-release contract spec pins `config_version = 1`, protocol `strdl/1`,
  Tree-sitter ABI 15 / parser `3.0.2`, LSP `1.9.4`, Node 24 release notes, and
  the required gate's exclusion of opt-in integrations.
- Opt-in real LSP, Telescope, ABI, and hidden-engine scripts are documented in
  `docs/TEST_PLAN.md` and never called by `tests/run.sh`.
- Performance guard: eval trigger path should stay near ~16 ms of synchronous
  work on a typical buffer; frame handling should stay near the 4 ms budget and
  not block typing. Overruns are recorded as advisory measurements and never
  fail a required gate.
- Required CI runs on Linux/macOS with Neovim 0.11 and current stable, Node 24
  baseline; nightly Neovim and Node 26 are advisory/opt-in; Windows is
  best-effort later.

## 12. Roadmap

The authoritative, living roadmap is [`docs/ROADMAP.md`](docs/ROADMAP.md). It
owns all future improvements, deferred items, known limitations, priorities, and
exit criteria. This specification owns locked decisions and current behavior;
[`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) remains the record
of completed work packages. Do not duplicate roadmap detail here.

## 13. Deferred optimization / future work

All deferred optimizations and future ideas are tracked in
[`docs/ROADMAP.md`](docs/ROADMAP.md). The constraints in this specification
still apply: no production telemetry, no implicit dependency installation,
opt-in external I/O, and no grammar or parser vendoring.

## 14. Risks, open questions, and decisions

- **Naming/licensing:** Decision made: this project is `strdl.nvim`, avoiding
  the existing `gruvw/strudel.nvim` and Strudel's unofficial-name guidance.
  Still verify AGPL-3.0-or-later compatibility before publishing and do not
  imply official endorsement.
- **Headless engine internals:** controlling Strudel through a bundled page and
  `window.strudelMirror` depends on browser/page internals that may change.
  Health checks and version pins are essential.
- **Visible-browser requirement removed:** the engine runs hidden; no window
  management is required, but Chromium remains a process dependency for Web
  Audio, draw, and Hydra.
- **Autoplay policy / consent UX:** hidden mode still needs an explicit gesture
  path; the default `false` never simulates one, and `'prompt'` must ask without
  surprising the performer. The helper enforces consent independently, so the
  two layers can disagree. Health must make the state obvious (`not granted`,
  `prompt configured`, `granted`). ([ADR
  0012](docs/adr/0012-explicit-autoplay-consent.md))
- **Helper/protocol drift:** the `strdl/1` envelope and lockfile-pinned
  helper/@strudel versions may change upstream. Handshake validation and
  release-pinned versions are required; exact numbers must be recorded, not
  guessed. (ADR 0013)
- **Session ownership:** owned versus attached processes must be tracked
  precisely, or `:StrdlQuit` /`VimLeavePre` could kill a user's helper or leave
  ours orphaned. (ADR 0014)
- **Eval fairness:** latest-only coalescing can starve earlier requests; strict
  ordering plus bounded history must make behavior predictable. `refresh_only`
  must never start a set accidentally. (ADR 0015)
- **Hydra/WebGL compatibility:** opt-in Hydra inline/background frames require
  WebGL support on the local Chromium; when unavailable,
  `make real-engine-hydra` cannot capture frames and the wizard records a
  `skip`. Local vendoring avoids network dependence but increases repo size.
- **Inline image performance:** local PNG capture and inline placement are
  expensive; keep `visual.image.fps` low by default, bound frame bytes, and
  treat budget numbers as targets until measured. A failed render must never
  block audio.
- **Image backend drift:** `vim.ui.img` APIs and terminal graphics support can
  change. Missing support yields one notice and zero visuals rather than a
  different backend. (ADR-0044)
- **Telescope optionality:** extension APIs can change; pin a compatible
  Telescope version range and keep the `vim.ui.select` fallback.
- **Fragment semantics:** partial eval is not native to Strudel; declarations
  and `$:` labels must be composed carefully. Prefer whole-buffer fallback when
  uncertain.
- **LSP version drift:** the published `1.9.4` server includes additive
  negotiated features; the plugin keeps conservative capability gating so editor
  behavior does not depend on them (ADR-0022).
- **Parser ABI:** ABI 15 requires a modern Neovim/Tree-sitter runtime; do not
  silently fall back to an incompatible parser.
- **Parser pin:** the editor pins `tree-sitter-strudel@3.0.2` (ADR-0084); the
  published `strudel-lsp-server@1.9.4` bundles the same `3.0.2` grammar
  (ADR-0085). The 3.0.2 CST change (`assignment_expression.operator` field,
  widened binary operators) requires matching official queries.
- **Grammar gaps:** object shorthand, object destructuring, rest/spread args,
  default imports, regex literals, and mini-notation internals remain outside
  the official grammar; 3.0.2 closed `%`, `&&` /`||`, `??`, `?.`, and non-ASCII
  identifier gaps on both the editor and the LSP server. The client no longer
  filters any `syntax-error` diagnostic (ADR-0085).
- **Locals are syntactic:** `@local.reference` is over-inclusive and definition
  coverage is incomplete; do not use it as a semantic index.
- **Docs drift:** grammar docs cite 1.5.0 in places and historical capture
  tables list removed captures. Treat query files and `src/node-types.json` as
  source of truth.
- **Auto-eval risk:** aggressive auto-eval can be musically dangerous; keep
  `refresh_only` default, opt-in `autostart`, and cancel on
  BufLeave/FocusLost/panic/stop/error.
- **Workspace trust:** `.strdl/config.json` is data only; snippet paths and
  recents/favorites must not become arbitrary code execution or leak private
  paths. (ADR 0018)
- **Platform limits:** Linux/macOS are required first; Windows is
  later/best-effort. Kitty graphics are the best path for `vim.ui.img`, with
  WezTerm/iTerm2/tmux passthrough best-effort; there is no text fallback. (ADR
  0017, ADR-0044)
- **Capture/I-O surface:** `renderPatternAudio()` reinitializes audio after
  rendering, and OSC/WebMIDI are opt-in P2 features with their own
  security/permission questions. Real-device verification is opt-in and outside
  the deterministic gate. (ADR 0019)
- **Latency numbers are advisory:** server benchmarks are not editor latency
  guarantees; only `strdl.perf()` measurements should be presented as plugin
  budgets.
- **Licensing check:** AGPL-3.0-or-later compatibility for bundled helper
  packages was audited in
  [ADR-0025](docs/adr/0025-license-and-provenance-audit.md).
  `strudel-atlas` is licensed AGPL-3.0-or-later.

## Sources

Core projects:

- [strudel-lsp-server](https://github.com/PedroZappa/strudel-lsp-server) —
  [README](https://github.com/PedroZappa/strudel-lsp-server#readme),
  [LSP_FEATURES.md](https://github.com/PedroZappa/strudel-lsp-server/blob/main/docs/LSP_FEATURES.md),
  [DECISIONS.md](https://github.com/PedroZappa/strudel-lsp-server/blob/main/docs/DECISIONS.md),
  [PERFORMANCE.md](https://github.com/PedroZappa/strudel-lsp-server/blob/main/docs/PERFORMANCE.md),
  [Neovim smoke client](https://github.com/PedroZappa/strudel-lsp-server/blob/main/smoke/nvim/init.lua).
- [tree-sitter-strdl](https://github.com/PedroZappa/tree-sitter-strdl) —
  [README](https://github.com/PedroZappa/tree-sitter-strdl#readme),
  [grammar architecture](https://github.com/PedroZappa/tree-sitter-strdl/blob/main/docs/grammar-architecture.md),
  [queries](https://github.com/PedroZappa/tree-sitter-strdl/blob/main/docs/queries.md),
  [syntax coverage](https://github.com/PedroZappa/tree-sitter-strdl/blob/main/docs/syntax-coverage-matrix.md),
  [compatibility](https://github.com/PedroZappa/tree-sitter-strdl/blob/main/docs/compatibility.md).
- [Strudel on Codeberg](https://codeberg.org/uzu/strudel) —
  [REPL technical manual](https://codeberg.org/uzu/strudel/src/branch/main/website/src/pages/technical-manual/repl.mdx),
  [@strudel/web README](https://codeberg.org/uzu/strudel/src/branch/main/packages/web/README.md),
  [@strudel/repl README](https://codeberg.org/uzu/strudel/src/branch/main/packages/repl/README.md),
  [@strudel/hydra README](https://codeberg.org/uzu/strudel/src/branch/main/packages/hydra/README.md),
  [@strudel/draw README](https://codeberg.org/uzu/strudel/src/branch/main/packages/draw/README.md),
  [headless-repl example](https://codeberg.org/uzu/strudel/src/branch/main/examples/headless-repl),
  [FAQ editor integrations](https://codeberg.org/uzu/strudel/src/branch/main/website/src/pages/learn/faq.mdx).
- [Archived Strudel GitHub mirror](https://github.com/tidalcycles/strudel).

Prior art and platform APIs:

- [gruvw/strudel.nvim](https://github.com/gruvw/strudel.nvim) — browser/CDP
  integration reference and naming conflict.
- [Strudel VS](https://marketplace.visualstudio.com/items?itemName=cmillsdev.strudelvs).
- [Neovim LSP documentation](https://neovim.io/doc/user/lsp.html).
- [Neovim Tree-sitter documentation](https://neovim.io/doc/user/treesitter.html).
- [Neovim API documentation](https://neovim.io/doc/user/api.html) and
  [autocommand documentation](https://neovim.io/doc/user/autocmd.html) —
  `VimLeavePre`, stable event payloads.
- [Neovim Lua `vim.ui` documentation](https://neovim.io/doc/user/lua.html#vim.ui.select)
  — picker fallback.
- [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) — optional
  snippets picker.
