# strdl.nvim

Neovim integration for [Strudel](https://codeberg.org/uzu/strudel) live coding — with no visible browser window.

> **Status: WP1 foundation, WP2 LSP lifecycle, and the deterministic WP3–WP10 cores plus the WP7 gate increment are implemented.** Filetype detection, config validation/migration, Tree-sitter query registration, health, `:StrdlInfo`, published-v1 stdio LSP attach, settings sync, capability-gated editing UX, `:StrdlRestartLsp`, and `:StrdlDiagnostics` are available. WP3 adds the `strdl/1` helper protocol, provider state machine, explicit/prompted autoplay consent, latest-eval coalescing, `:StrdlStart`, `:StrdlQuit`, `:StrdlConnect`, `:StrdlDisconnect`, and `:StrdlEnableAudio`. WP3 hardening adds bounded internal reconnect/backoff on unexpected helper exit, reason-bearing `StrdlStatusChanged` events with matching `StrdlLog` entries, full handshake output in `:checkhealth`, and helper-side reattach after disconnect. WP3 is DONE: the opt-in real hidden-Chromium smoke passed handshake, connect, evaluate, and quit with locally vendored Strudel assets. WP4 adds the deterministic visual core: helper visual protocol/frame validation, bounded Lua stream/state/backends/native renderer, fake-based tests, and thin commands. WP4 is DONE: the same smoke verified a real `draw`/`pianoroll` PNG frame from bundled assets; WP9 adds six draw views, focus projection, accessibility, and helper-side snapshots with buffered-frame fallback. WP5 adds whole-buffer default eval, explicit fragment composition, parse/size safety, bounded history, refresh-only auto-eval with cancellation, versioned eval autocommands, eval marks, quickfix/scratch logs, the canonical API, and thin commands. WP5 is DONE after opt-in real hidden-Chromium evaluation/stop/panic-control verification and recorded advisory latency/fps measurement; WP12 completed its dashboard, glossary, and troubleshooting UX. WP6 adds deterministic snippet discovery, an optional Telescope extension with stub-based tests, an action-identical `vim.ui.select` fallback, syntax-highlighted previews, new-buffer/insert/preview-only actions, and no auto-eval-on-pick. WP6 is DONE after opt-in real Telescope verification and active Tree-sitter highlighting with the pinned parser; snippet trust/recents are enforced in WP10 and local samples are browseable there. WP7 adds named deterministic test layers, a first-release CI workflow, opt-in real LSP/Telescope/ABI/engine scripts, a changelog, and [`docs/RELEASE.md`](docs/RELEASE.md); required CI run 46315070324 passed all four platform/version jobs at candidate commit `670e07a`, so WP7 is DONE. Helper lockfile/assets, the real hidden-engine smoke, and the pinned-v1 real LSP smoke are verified. WP8 adds deterministic advisory perf counters, bounded helper-event backpressure, strict control priority, structured/redacted logs, versioned event/status schemas, a measured `:StrdlPerf`, and a local JSON `health_report()`; the local advisory timing and opt-in real hidden-engine verification are reported in [`docs/TEST_PLAN.md`](docs/TEST_PLAN.md) without gating CI, required CI run 46380252373 passed at release commit `e330338`, and the v0.1.0 tag and GitHub release are published, so WP8 is DONE. WP9's six-view/focus/snapshot/accessibility core is implemented, Hydra assets are vendored with approved AGPL pins, and the opt-in real Hydra PNG capture passed, so WP9 is DONE. WP10 adds data-only project config, workspace-scoped snippet trust/state with resolved accepted roots and strict deny, and local sample browsing through the shared picker. WP11 adds local WAV/PNG/event-log export, opt-in OSC/WebMIDI configuration, and validated audio knobs behind explicit runtime gates; `NO_COLOR=1 make verify` passes 211 checks with fakes only. Real WAV rendering and real external devices remain opt-in and outside the required gate. WP12 adds the tutorial, dashboard, optional text objects, statusline helper, and onboarding docs. WP13 adds named session registry, per-session runtime instances, VimLeavePre cleanup across sessions, and local persistence opt-in. All work packages WP0–WP13 are implemented. The authoritative design is [`SPEC.md`](SPEC.md), the completed work-package record is [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md), and future work is in [`docs/ROADMAP.md`](docs/ROADMAP.md).

`strdl.nvim` will combine:

- Tree-sitter syntax highlighting and structure-aware selection for `.strudel` / `.strdl` files (filetype `strudel`, ABI 15 parser pin `tree-sitter-strudel@2.1.0`, language `strudel`, scope `source.strdl`).
- The published [`strudel-lsp-server@1.2.1`](https://github.com/PedroZappa/strudel-lsp-server) over stdio via built-in `vim.lsp` — no mandatory `nvim-lspconfig` — for completion, hover, signature help, conservative diagnostics, navigation, refactors, semantic tokens, and mini-notation assistance.
- A **hidden headless Strudel engine** driven by a local Node helper. Web Audio, `@strudel/draw`, and Hydra run in a browser process the performer never has to see or manage.
- **Visuals inside Neovim** (`strdl://visual/draw|hydra|native`, filetype `strdl-visual`): streamed frames via an auto-detected image backend (`vim.ui.img` 0.13+, image.nvim/ueberzugpp, ANSI/ASCII), six canonical draw views, focus projection, accessible fallbacks, and a native pattern visualizer with a `steps` style.
- An optional **Telescope snippets/samples picker** (`:Telescope strdl snippets`, `:Telescope strdl samples`) with a `vim.ui.select` fallback that exposes the same default/insert/preview actions. Local samples come from `workspace.sample_root`; no remote fetch or auto-evaluation occurs on pick.

The name `strdl.nvim` intentionally avoids the existing [`gruvw/strudel.nvim`](https://github.com/gruvw/strudel.nvim) and Strudel's unofficial-name guidance. Lua module: `strdl`. Health: `:checkhealth strdl` (`:StrdlHealth` is an alias). No telemetry.

## Planned requirements

- **Neovim 0.11+** with built-in `vim.lsp` and a Tree-sitter runtime supporting ABI 15; `vim.ui.img` needs Neovim 0.13+.
- **`strudel-lsp-server@1.2.1`** for LSP features. The server requires Node `^24 || ^26` and npm `>=11 <12`; CI baseline is Node 24, with Node 26 accepted/opt-in.
- **`tree-sitter-strudel@2.1.0`** parser (or a newer parser whose CST has been verified compatible). Only `highlights.scm` and `locals.scm` are shipped. An existing ABI 15 parser is detected automatically; set `parser.auto_install = true` or call `require('strdl.ts').install()` to build the pinned parser with `npm`, `tar`, and `tree-sitter` CLI >= 0.25. No download happens by default.
- Optional, for runtime and visuals: a local Node helper, a headless Chromium/CDP-capable browser, explicit per-session audio consent, and an image backend or the ANSI/ASCII fallback.
- Optional, for snippets: `telescope.nvim`. Without it, `:StrdlSnippets` uses `vim.ui.select`.
- Linux and macOS are first-release targets; Windows is later/best-effort.

Editing, Tree-sitter, and LSP features work without the runtime helper, image backend, or Telescope.

## Installation

lazy.nvim:

```lua
{
  'zedro/strdl.nvim',
  -- ftdetect must run before FileType; avoid lazy-loading on FileType alone.
  lazy = false,
  opts = { config_version = 1 },
}
```

packer.nvim:

```lua
use({
  'zedro/strdl.nvim',
  config = function()
    require('strdl').setup({ config_version = 1 })
  end,
})
```

Manual installation: clone this repository into a directory on `runtimepath` and call `require('strdl').setup({ config_version = 1 })`.

Install the language server separately, or let the plugin do it on demand:

```sh
npm install --global strudel-lsp-server@1.2.1
```

For one-plugin convenience, run `:StrdlBootstrap` (or `make bootstrap`). It asks
for confirmation, installs the pinned server into `stdpath('data')/strdl/npm`
without touching global npm, and builds the pinned parser through the existing
opt-in path. Nothing is installed during `setup()`.

The Node helper is installed from the bundled `runtime-helper/` directory; exact helper and `@strudel` package versions are pinned in `runtime-helper/package-lock.json`. Run `npm ci --prefix runtime-helper`, then `make vendor-strudel` (or `npm --prefix runtime-helper run vendor-strudel`) after installing or changing pinned versions. The vendored ESM bundles and their `LICENSE` files live under `runtime-helper/public/vendor/@strudel/`, and the helper serves that page from an ephemeral loopback HTTP server; no network fetch or `file://` import is used. The helper speaks envelope version `strdl/1` and reports its version, bundled package versions, Chromium version, and capabilities in a handshake. After a successful start, `:checkhealth strdl` prints the full negotiated handshake (`helper_version`, `protocol_version`, bundled `@strudel` package versions, Chromium version, and capabilities); `strdl.health_report()` returns a local JSON report containing health data plus perf/status/event schemas.

Parser installation will be reported by `:checkhealth strdl`; the plugin will own parser acquisition/registration rather than relying on `nvim-treesitter`. Generated Vim help tags (`doc/tags`) will ship with releases; until then, run `:helptags doc` locally.

## Quick start (current subset)

1. On a fresh machine, run `:StrdlBootstrap` once and confirm the prompt. It installs the pinned LSP and builds the pinned parser into `stdpath('data')/strdl` without global npm changes; `:checkhealth strdl` then verifies both. Manual installs are still supported — see the installation section above.
2. Open a `.strudel` file and run `:checkhealth strdl`; resolve any missing parser/server/runtime/visual items.
3. Use `K` for hover, `<C-x><C-o>` for completion, `gd` for definition, and `grr` for references (never a `gr` mapping).
4. Run `:StrdlStart` to create/own the helper and hidden Chromium. It reaches `ready` **without audio**; `:StrdlConnect` is for an already-running helper. The protocol and state machine are gated with fakes, and the opt-in real-engine smoke passes with the pinned helper dependencies and vendored local assets. With `runtime.reconnect = true`, an unexpected helper exit triggers bounded internal exponential backoff: a fresh helper re-handshakes and reattaches the engine. Explicit disconnect/quit never retry; see the reason-bearing `StrdlStatusChanged` and `StrdlLog` events in [`doc/strdl.txt`](doc/strdl.txt).
5. Run `:StrdlEnableAudio` when you want sound. By default `runtime.engine.autoplay_gesture = false` means no gesture is simulated; `'prompt'` asks through `vim.ui.select` on first audio start. The grant is per session only.
6. Evaluate with `<leader>se` (scope `auto`) or `<leader>sE` / bare `:StrdlEval` (whole buffer). Stop with `<leader>sS`; hardened panic with `<leader>sH`. Auto-eval defaults to `refresh_only` and cannot start a set.
7. Show the deterministic visual core with `:StrdlVisual native` (canonical form `:StrdlVisual [source] [layout]`; source-only is shorthand), or toggle it with `<leader>sv`. Use `:StrdlVisualSummary` for a textual event summary and `:StrdlVisualSnapshot [path]` for a local PNG snapshot from the helper or a buffered `draw`/`hydra` frame. Native snapshot is unsupported; its text equivalent is `:StrdlVisualSummary`. Capture pauses when a visual is not visible.
8. Browse snippets with `<leader>sn`, `:StrdlSnippets`, or `:Telescope strdl snippets` when Telescope is installed. Add directories with `snippets.dirs`; an opt-in example set lives in `snippets/`. Picking never evaluates automatically.
9. Browse local samples with `:StrdlSamples [filter]`, `strdl.samples('local:', opts)`, or `:Telescope strdl samples`. Samples are resolved under `workspace.sample_root` (default `samples`) relative to the project root. Paths outside trusted roots require `strdl.workspace.accept_external(path)` in the default `warn` mode.
10. Open `:StrdlTutorial` for the local quick-start guide, or bare `:Strdl` for the dashboard showing session, consent, and visual state. `:StrdlPerf` shows advisory budgets, counters, duration samples, and observed queue depths. `make perf-advisory` records local median/p95 timing and frame-throughput fps from fakes outside the required gates.
11. Export explicitly with `:StrdlExportWav [path]`, `:StrdlExportPng [path]`, or `:StrdlExportEvents [path]`. All exports are disabled until their `runtime.io.export` kind is enabled and all paths stay under `runtime.io.export.dir` (default `.strdl/export`). OSC and WebMIDI are off by default; `:StrdlConfigureOsc on [host] [port]` and `:StrdlConfigureMidi on` are separate opt-ins. Audio knobs are applied only when the helper handshake reports `@strudel/web` 1.3.0 or newer. See [`:help strdl-io`](doc/strdl.txt) for the full contract.

## Command and API summary (current subset)

This is the canonical command/API table shared with [`SPEC.md`](SPEC.md); entries marked planned are future work:

| Command | Lua API | Purpose |
| --- | --- | --- |
| `:Strdl` | `strdl.dashboard()` | Dashboard showing session, consent, visual state, and common actions. |
| `:StrdlEval [scope] [bufnr]` | `strdl.eval({ scope = 'buffer', bufnr = nil })` | Evaluate `auto`, `node`, `line`, `selection`, or `buffer`; no arguments mean `buffer` in the current buffer. |
| `:StrdlStop` | `strdl.stop()` | Stop the scheduler via `repl.stop()`. |
| `:StrdlPause` | `strdl.pause()` | Pause while preserving phase where the runtime supports it. |
| `:StrdlHush` | `strdl.hush()` | Global hush: clear named patterns and transforms. |
| `:StrdlPanic` | `strdl.panic()` | Harden stop: cancel queued/auto eval, then mute, stop, and hush. |
| `:StrdlTempo {bpm}` | `strdl.tempo(bpm)` | Set tempo; the mapping prefills the command line, with no modal prompt. |
| `:StrdlMute` | `strdl.mute()` | Toggle mute on the active runtime. |
| `:StrdlStart` | `strdl.start()` | Create/own the helper and hidden Chromium; reach `ready` without audio. |
| `:StrdlQuit` | `strdl.quit()` | Stop scheduler, close visuals, and kill owned processes. |
| `:StrdlConnect` | `strdl.connect()` | Attach the Lua transport to an already-running helper/custom provider. |
| `:StrdlDisconnect` | `strdl.disconnect()` | Detach the transport without killing the process. |
| `:StrdlEnableAudio` | `strdl.grant_autoplay()` | Grant audio-gesture consent for this session only. |
| `:StrdlVisual [source] [layout]` | `strdl.visual.show(source_or_opts)` | Show/toggle `draw`, `hydra`, `native`, or `all`; accepts a source shorthand or table opts. |
| `:StrdlVisualStop [source]` | `strdl.visual.stop(source_or_opts)` | Stop capture and close visual windows/buffers; accepts the same shorthand/opts form. |
| — | `strdl.visual.status({ source = 'all' })` | Report visual source, layout, and backend state; `'all'` is accepted. |
| `:StrdlVisualSummary` | `strdl.visual.summary({})` | Printable/textual event summary; the API accepts `source = 'all'`. |
| `:StrdlVisualSnapshot [path]` | `strdl.visual.snapshot({ path = path })` | Write a local PNG from the helper or a buffered `draw`/`hydra` frame; API-only `source` selects `draw`/`hydra`, native is unsupported. |
| — | `strdl.visual.visibility({ source, visible, window, session })` | Send the `visual_visibility` state for a managed window. |
| `:StrdlExportWav [path]` | `strdl.export_wav({ path?, session? })` | Write a local WAV from the active pattern and reinitialize audio afterward. |
| `:StrdlExportPng [path]` | `strdl.export_png({ path?, source?, window? })` | Write a helper-side PNG snapshot for `draw`/`hydra`. |
| `:StrdlExportEvents [path]` | `strdl.export_events({ path?, session? })` | Write redacted structured events as local JSONL. |
| `:StrdlConfigureOsc on\|off [host] [port]` | `strdl.configure_osc({ enable?, host?, port? })` | Opt in/out of OSC output; disabled by default. |
| `:StrdlConfigureMidi on\|off` | `strdl.configure_midi({ enable? })` | Opt in/out of WebMIDI access; disabled by default. |
| `:StrdlPerf` | `strdl.perf()` | Show advisory budgets, counters, duration samples, and observed queue depths. |
| `:StrdlTutorial` | `strdl.tutorial()` | Open the offline, local quick-start lessons. |
| `:StrdlSnippets` / `:Telescope strdl snippets` | `strdl.snippets.pick()` | Browse snippets; picking never auto-evaluates. |
| — | `strdl.snippets.available()` | List discovered snippets and metadata. |
| — | `strdl.snippets.register_dirs(dirs)` | Register snippet directories at runtime. |
| `:StrdlSamples [filter]` / `:Telescope strdl samples` | `strdl.samples('local:', opts)` | Browse local samples through the shared picker/fallback; no remote fetch or auto-eval. |
| — | `strdl.samples_available(opts)` | List deterministic local sample entries. |
| — | `strdl.workspace.accept_external(path)` / `strdl.workspace.trust(path)` | Accept an external path for the current session. |
| — | `strdl.workspace.reload()` / `strdl.workspace.state()` | Reload project data or inspect recents/favorites and storage state. |
| `:StrdlLogs` | `strdl.logs()` | Open structured runtime logs/errors. |
| `:StrdlInfo` | `strdl.info()` | Show session, LSP, parser, visual, and runtime status. |
| — | `strdl.status()` | Machine-readable current status snapshot. |
| `:StrdlHistory` | `strdl.history()` | Open bounded eval history. |
| `:StrdlRestartLsp` | `strdl.restart_lsp()` | Restart the language server. |
| `:StrdlToggleAutoEval` | `strdl.toggle_auto_eval()` | Toggle opt-in auto-eval. |
| — | `strdl.sessions()` | Experimental session listing until multi-session lands. |
| `:StrdlDiagnostics mute|unmute|toggle` | `strdl.diagnostics(action)` | Control diagnostic display without stopping the server. |
| `:StrdlHealth` (alias of `:checkhealth strdl`) | `strdl.health()`, `strdl.health_report()` | Run health checks / export a health report. |
| — | `strdl.setup(opts)` | Configure the plugin once at startup. |

## Planned platform and terminal matrix

| Platform / terminal | Planned status | Notes |
| --- | --- | --- |
| Linux | Required for first release | Kitty graphics best; WezTerm/iTerm2/tmux passthrough best-effort; ANSI/ASCII fallback guaranteed. |
| macOS | Required for first release | Kitty best where available; iTerm2/tmux passthrough best-effort; ANSI/ASCII fallback guaranteed. |
| Windows | Later / best-effort | Not a first-release target; audio/graphics behavior to be validated separately. |

Hydra/WebGL capture may fail without graphics support; the native pattern visualizer and audio remain available. Hydra assets are vendored locally, so the hidden engine never fetches from unpkg.

## Documentation

- [Product and technical specification](SPEC.md)
- [Vim help reference](doc/strdl.txt)
- [Architecture decision records](docs/adr/README.md) — existing ADRs 0001–0011; new ADRs [0012](docs/adr/0012-explicit-autoplay-consent.md) (consent), [0013](docs/adr/0013-versioned-helper-protocol.md) (protocol/stability), [0014](docs/adr/0014-session-lifecycle-and-cleanup.md) (sessions), [0015](docs/adr/0015-evaluation-policy-and-api-parity.md) (eval/API), [0016](docs/adr/0016-visual-source-window-and-accessibility-contract.md) (visuals/accessibility), [0017](docs/adr/0017-linux-macos-first-release-platforms.md) (platforms), [0018](docs/adr/0018-project-config-and-snippet-trust.md) (workspace/snippet trust), [0019](docs/adr/0019-capture-export-and-external-io.md) (capture/I-O).
- [Implementation plan](docs/IMPLEMENTATION_PLAN.md)
- [Test and CI plan](docs/TEST_PLAN.md)
- [Release notes and checklist](docs/RELEASE.md)
- [Changelog](CHANGELOG.md)
- [Plugin skeleton and interfaces](docs/PLUGIN_SKELETON.md)

## Development

The [`Makefile`](Makefile) is the canonical developer entry point; run `make help` for the full target list.

```sh
make test                          # all deterministic specs via tests/run.sh
make test-layer LAYER=picker       # one named layer: all|unit|lsp|runtime|visual|picker
make check                         # Lua syntax parsing, tests, and tracked-file whitespace
make verify                        # check plus a structured :checkhealth strdl report
make docs-tags                     # generate doc/tags locally
make dev-config                    # print a portable dev config using npm packages
make bootstrap                     # opt-in LSP + parser install into the data directory
make parser-install                # explicit opt-in parser download/build
```

The required CI matrix is in [`.github/workflows/test.yml`](.github/workflows/test.yml).
It runs `NO_COLOR=1 make verify` on Linux and macOS with Neovim 0.11 and stable
using Node 24; nightly Neovim and Node 26 are opt-in advisory jobs.

Test output is colorized by default and ends with passed/failed counters plus failure details when a check fails; set `NO_COLOR=1` or `STRDL_NO_COLOR=1` to disable ANSI color.

Integration scripts under `tests/integration/` are opt-in and are never called by `tests/run.sh` or `make test`: `real_headless_engine.sh` (`STRDL_REAL_ENGINE=1`, also `make real-engine-smoke`), `real_engine_perf.mjs` (`STRDL_REAL_ENGINE=1`, also `make real-engine-perf`), `real_engine_controls.mjs` (`STRDL_REAL_ENGINE=1`, also `make real-engine-controls`), `real_lsp.sh` (`STRDL_REAL_LSP=1`), `real_telescope.sh` (`STRDL_REAL_TELESCOPE=1`), and `abi_check.sh` (`STRDL_ABI_CHECK=1`). They print `SKIP` unless enabled and prerequisites are present. No script installs software or contacts a network service. See [`docs/RELEASE.md`](docs/RELEASE.md) for release gates and blockers.

`make parser-install` may download and build `tree-sitter-strudel@2.1.0`; it is never part of `check` or `verify`. For a portable development setup based on published npm packages rather than sibling checkouts, see [`docs/LOCAL_DEVELOPMENT.md`](docs/LOCAL_DEVELOPMENT.md). Future improvements and deferred work are tracked in [`docs/ROADMAP.md`](docs/ROADMAP.md). Contributor and agent workflow rules are in [`AGENTS.md`](AGENTS.md), and the gating test policy is in [`docs/TEST_PLAN.md`](docs/TEST_PLAN.md).

## License

AGPL-3.0. See [`LICENSE`](LICENSE). This project is unofficial and is not endorsed by the Strudel maintainers; AGPL compatibility of bundled helper packages was audited in [`docs/adr/0025-license-and-provenance-audit.md`](docs/adr/0025-license-and-provenance-audit.md); `strudel-atlas` is not redistributed here.
