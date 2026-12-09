# strdl.nvim

Neovim integration for [Strudel](https://codeberg.org/uzu/strudel) live coding —
with no visible browser window.

`strdl.nvim` is an editor integration and runtime client, not a language server.
It brings Tree-sitter editing, the published Strudel language server, a hidden
Node + Chromium engine, and visuals into Neovim. It is local-first and emits no
telemetry: composition text, frames, diagnostics, events, and timing data stay
on your machine.

**Status:** all work packages WP0–WP13 are implemented; `v0.1.0` is tagged and
published, and the `v1.0.0` release-readiness work is recorded in
[`CHANGELOG.md`](CHANGELOG.md) and [`docs/RELEASE.md`](docs/RELEASE.md). See
[`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) for the completed
work record and [`docs/ROADMAP.md`](docs/ROADMAP.md) for outstanding work;
completed roadmap items are archived in
[`docs/archive/`](docs/archive/).

> This project is unofficial and is not endorsed by the Strudel maintainers.
> The name `strdl.nvim` avoids the existing `gruvw/strudel.nvim` and Strudel's
> unofficial-name guidance. Lua module: `strdl`.

## Features

- **Editing** — filetype `strudel` for `.strudel` / `.strdl`, ABI 15 Tree-sitter
  highlighting with the official queries, folds, and incremental selection.
- **Language server** — the published
  [`strudel-lsp-server@1.4.0`](https://github.com/PedroZappa/strudel-lsp-server)
  over stdio through built-in `vim.lsp` (no mandatory `nvim-lspconfig`):
  completion, hover, signature help, conservative diagnostics, navigation,
  refactors, semantic tokens, and mini-notation assistance.
- **Hidden runtime** — a local Node helper owns a headless Chromium running
  `@strudel/web`, Web Audio, `@strudel/draw`, and Hydra. No browser window needs
  to be opened, focused, or managed. Audio starts only after explicit,
  per-session consent.
- **Visuals in Neovim** — `strdl://visual/draw|hydra|native` windows
  (filetype `strdl-visual`) with an auto-detected image backend
  (`vim.ui.img` 0.13+, `image.nvim`, `ueberzugpp`, ANSI, ASCII), six canonical
  draw views, focus projection, accessible fallbacks, and a native `steps`
  visualizer that needs no image protocol. The default `inline` layout renders
  code-derived text widgets as virtual lines directly under the evaluated code
  line, one per detected widget call, without opening a window or changing the
  buffer. Pass `layout = 'float'` for a window; playhead, color mapping, and
  option parsing remain target behavior (ADR-0033).
- **Safe evaluation** — whole-buffer default with explicit fragments, bounded
  history, latest-only coalescing, parse/size safety, and non-modal feedback.
- **Snippets and samples** — optional `:Telescope strdl snippets` / `samples`
  pickers with action-identical `vim.ui.select` fallbacks; picking never
  evaluates code.
- **Explicit local I/O** — opt-in WAV/PNG/JSONL export under a configured
  directory, plus opt-in OSC and WebMIDI. Nothing records or connects implicitly.

## Requirements

| Component | Requirement |
| --- | --- |
| Neovim | 0.11+ with built-in `vim.lsp`; `vim.ui.img` needs 0.13+ |
| Tree-sitter runtime | ABI 15 |
| LSP server | `strudel-lsp-server@1.4.0`; it requires Node `^24 \|\| ^26` and npm `>=11 <12` |
| Parser | `tree-sitter-strudel@2.1.1` (language `strudel`, scope `source.strdl`) |
| Runtime/visuals (optional) | Local Node helper, headless CDP-capable Chromium, image backend or ANSI/ASCII fallback |
| Snippets (optional) | `telescope.nvim`; otherwise the built-in fallback picker is used |
| Platforms | Linux and macOS first; Windows later / best-effort |

Editing, Tree-sitter, and LSP all work without the runtime helper, an image
backend, or Telescope. CI targets Node 24; Node 26 and nightly Neovim are
opt-in advisory jobs.

## Installation

With lazy.nvim:

```lua
{
  'PedroZappa/strdl-nvim',
  -- ftdetect must run before FileType; do not lazy-load on FileType alone.
  lazy = false,
  opts = { config_version = 1 },
}
```

With packer.nvim:

```lua
use({
  'PedroZappa/strdl-nvim',
  config = function()
    require('strdl').setup({ config_version = 1 })
  end,
})
```

Manually: clone this repository into a directory on `runtimepath` and call
`require('strdl').setup({ config_version = 1 })`.

Install the language server separately with
`npm install --global strudel-lsp-server@1.4.0`, or run the opt-in
`:StrdlBootstrap` command. It asks for confirmation, then installs the pinned
server under `stdpath('data')/strdl/npm` plus the pinned parser, without
touching global npm. The shell equivalent `make bootstrap` is non-interactive.
Nothing is downloaded or built during `setup()`. Runtime consent is still
explicit: `:StrdlEnableAudio` must be run each session, and it now reports an
error if the runtime has not been started.

An existing ABI 15 parser is detected automatically. To build the pinned
parser, set `parser.auto_install = true`, call `require('strdl.ts').install()`,
or run `make parser-install`. The runtime helper is installed from the bundled
`runtime-helper/` directory: run `npm ci --prefix runtime-helper` and then
`make vendor-strudel`. Helper and `@strudel` versions are pinned in
`runtime-helper/package-lock.json`; local ESM bundles and their licenses live
under `runtime-helper/public/vendor/@strudel/`. Generate local help tags with
`make docs-tags`.

## Quick start

1. Run `:StrdlBootstrap` once on a fresh machine and confirm the prompt, or
   install the LSP and parser manually as described above.
2. Open a `.strudel` file and run `:checkhealth strdl` (`:StrdlHealth` is an
   alias). Resolve any missing server, parser, helper, or Chromium item.
3. Use `K` for hover, `gd` for definition, `grr` for references, and
   `<C-x><C-o>` for omnifunc completion. These follow the conventional Neovim
   LSP bindings; leader aliases such as `<leader>sh` remain available, and
   mappings are added only where the server advertises support.
4. Run `:StrdlStart` to start the helper and hidden Chromium. It reaches
   `ready` **without audio**. `:StrdlConnect` attaches to a running helper (or
   launches and owns one if none is running). With `runtime.reconnect = true`,
   only an unexpected helper exit triggers bounded internal backoff and
   reattachment.
5. Run `:StrdlEnableAudio` when you want sound. By default no browser gesture
   is simulated; `'prompt'` asks through `vim.ui.select` on first audio start.
   Consent lasts for the current session only.
6. Evaluate with `:StrdlEval` / `<leader>sE` (whole buffer) or `<leader>se`
   (`auto`: selection, otherwise node, otherwise line). Stop with
   `<leader>sS`; use `<leader>sH` or `:StrdlPanic` to cancel pending work, mute,
   stop, and hush. Auto-eval is `refresh_only` by default and cannot start a set.
7. Show visuals with `:StrdlVisual native`, `:StrdlVisual draw`, or
   `:StrdlVisual hydra` (canonical form: `:StrdlVisual [source] [layout]`), or
   toggle with `<leader>sv`. Use `:StrdlVisual native inline` for an inline text
   widget under the last evaluated line. Use `:StrdlVisualSummary` for a text
   equivalent and `:StrdlVisualSnapshot [path]` for a local PNG.
8. Browse snippets with `<leader>sn`, `:StrdlSnippets`, or
   `:Telescope strdl snippets`; local samples with `:StrdlSamples [filter]` or
   `:Telescope strdl samples`. Picking never evaluates.
9. Open `:StrdlTutorial` for the offline quick start or bare `:Strdl` for the
   dashboard. `:StrdlPerf` shows advisory budgets and counters.
10. Export explicitly with `:StrdlExportWav [path]`, `:StrdlExportPng [path]`,
    or `:StrdlExportEvents [path]` after enabling the corresponding
    `runtime.io.export` kind. OSC and WebMIDI are separate opt-ins via
    `:StrdlConfigureOsc on [host] [port]` and `:StrdlConfigureMidi on`.

See the [User Manual](docs/USER_MANUAL.md) for a guided tour and
[`:help strdl.txt`](doc/strdl.txt) for the exhaustive reference.

## Command summary

| Command | Purpose |
| --- | --- |
| `:Strdl` / `:StrdlInfo` | Dashboard / combined status |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `node`, `line`, `selection`, or `buffer` (default: buffer) |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | Playback control |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Tempo / mute |
| `:StrdlStart` / `:StrdlQuit` / `:StrdlConnect` / `:StrdlDisconnect` | Session lifecycle |
| `:StrdlEnableAudio` | Per-session audio consent |
| `:StrdlVisual [source] [layout]` / `:StrdlVisualStop [source]` | Visual streams |
| `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Text summary / PNG snapshot |
| `:StrdlExportWav [path]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Explicit local exports |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | Explicit external I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers (Telescope or fallback) |
| `:StrdlToggleAutoEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance / health |
| `:StrdlPerf` / `:StrdlTutorial` / `:StrdlBootstrap` | Advisory metrics / offline guide / opt-in tooling |

Default keymaps are leader-scoped (`<leader>s`). The core mappings are
`<leader>se` (auto eval), `<leader>sE` (buffer eval), `<leader>sS` (stop),
`<leader>sH` (panic), `<leader>st` (prefill tempo), `<leader>sm` (mute),
`<leader>sd` (diagnostics), `<leader>sa` (auto-eval), `<leader>sv` (visuals),
and `<leader>sn` (snippets). Neovim's built-in `gd`, `grr`, `K`, and other
`gr*` mappings are not overridden. Set `keymaps.enable = false` to disable all
default mappings.

The plugin also maps standard LSP keys where the server supports them: `K`
(hover), `gd` (definition), `grr` (references, Neovim built-in), `grn` (rename),
`gra` (code action), `gO` (document symbols), and `<C-s>` in insert mode
(signature help). The leader LSP mappings are kept as aliases;
`keymaps.enable = false` disables all of them.

The full command and Lua API tables are in the
[User Manual](docs/USER_MANUAL.md#12-commands-keymaps-and-lua-api),
[`SPEC.md`](SPEC.md#7-commands-and-public-api), and
[`:help strdl-commands`](doc/strdl.txt).

## Configuration

Configure once at startup through your plugin manager's `opts`, or with
`require('strdl').setup(opts)`. The root schema version is `config_version = 1`.
A minimal, explicit setup:

```lua
require('strdl').setup({
  config_version = 1,
  parser = { auto_install = false },
  runtime = {
    engine = { autoplay_gesture = false },
    eval = { auto_eval_mode = 'refresh_only' },
  },
  visual = { native = { style = 'steps' } },
  snippets = { dirs = {} },
  ui = { logs = 'quickfix' },
})
```

Only `strudelLsp.diagnostics.enabled`, `strudelLsp.diagnostics.severity`, and
`strudelLsp.inlayHints.enabled` are forwarded to the language server. Unknown
keys are warned about and dropped. Project `.strdl/config.json` files are
data-only and never execute code; explicit `setup()` options take precedence.
See [`:help strdl-configuration`](doc/strdl.txt) and
[`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md) for the complete schema.

## Documentation

- **[User Manual](docs/USER_MANUAL.md)** — end-to-end guide to installation,
  editing, evaluation, sessions, visuals, snippets, export, and troubleshooting
- [Vim help reference](doc/strdl.txt) — in-editor command and API reference
- [Product and technical specification](SPEC.md) — requirements and locked decisions
- [Plugin skeleton and interfaces](docs/PLUGIN_SKELETON.md) — canonical config, API, and protocol contracts
- [Implementation plan](docs/IMPLEMENTATION_PLAN.md) — completed work packages
- [Roadmap](docs/ROADMAP.md) — outstanding work; [archive](docs/archive/) — completed and deferred items
- [Test and CI plan](docs/TEST_PLAN.md) — test architecture and gating policy
- [Release notes and checklist](docs/RELEASE.md) — release gates and compatibility
- [Local development](docs/LOCAL_DEVELOPMENT.md) — portable development setup
- [Architecture decision records](docs/adr/README.md) — design decisions and rationale
- [Changelog](CHANGELOG.md) — user-visible changes

## Development

The [`Makefile`](Makefile) is the canonical developer entry point; run
`make help` for the full target list.

```sh
make test                          # all deterministic specs via tests/run.sh
make test-layer LAYER=picker       # one named layer
make check                         # Lua syntax parsing, tests, tracked-file whitespace
make verify                        # check plus a structured :checkhealth strdl report
make docs-tags                     # generate doc/tags locally
make dev-config                    # portable dev config using published npm packages
make install-runtime               # opt-in helper deps + vendored Strudel/Hydra assets
make dev-session                   # isolated interactive Neovim feature check
make dev-nvim                      # your config, but this checkout's strdl.nvim
make bootstrap                     # opt-in LSP + parser install into the data directory
make parser-install                # explicit opt-in parser download/build
make helper-refresh                # opt-in helper reinstall + re-vendor assets
make perf-advisory                 # local advisory timing (never a CI gate)
```

`make install-runtime` installs the helper dependencies from the lockfile and
re-vendors the local Strudel/Hydra bundles (it is equivalent to
`make helper-refresh` with a clearer name). Run it once before
`make dev-session`, which starts Neovim with an isolated config directory, the
plugin loaded, and a local Hydra/draw demo pattern. It exports `CHROMIUM_PATH`
when a system browser is found, starts the hidden runtime automatically, and
checks prerequisites but never installs anything itself. Run
`:StrdlEnableAudio` for sound, then `:StrdlEval`.

Named layers are `all`, `unit`, `lsp`, `runtime`, `visual`, `picker`,
`observability`, `workspace`, `io`, `ux`, and `session`; the `integration` layer
is opt-in. `tests/run.sh` and `make test` are the authoritative test entry
points. Gating tests are deterministic and local: no real browser, visible
window, real LSP server, real Telescope, network access, or telemetry. Integration scripts under
`tests/integration/` are opt-in (`STRDL_REAL_ENGINE`, `STRDL_REAL_LSP`,
`STRDL_REAL_TELESCOPE`, `STRDL_ABI_CHECK`) and never run in the required gate.
`make parser-install` is explicitly opt-in because it may download and build a
parser; it is never part of `check` or `verify`.

Required CI runs `NO_COLOR=1 make verify` on Linux and macOS with Neovim 0.11
and stable using Node 24; nightly Neovim, Node 26, and Windows are advisory.
Test output is colorized by default; set `NO_COLOR=1` or `STRDL_NO_COLOR=1` to
disable ANSI color. Contributor and agent workflow rules are in
[`AGENTS.md`](AGENTS.md).

## License

AGPL-3.0. See [`LICENSE`](LICENSE). Bundled helper package licenses are audited
in [ADR-0025](docs/adr/0025-license-and-provenance-audit.md);
`strudel-atlas` is not redistributed here.
