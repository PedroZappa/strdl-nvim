# strdl.nvim

Neovim integration for [Strudel](https://codeberg.org/uzu/strudel) live coding —
with no visible browser window.

`strdl.nvim` is an editor integration and runtime client, not a language server.
It brings Tree-sitter editing, the published Strudel language server, a hidden
Node + Chromium engine, and image-only inline visuals into Neovim. It is
local-first and emits no telemetry: composition text, frames, diagnostics,
events, and timing data stay on your machine.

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
  [`strudel-lsp-server@1.5.0`](https://github.com/PedroZappa/strudel-lsp-server)
  over stdio through built-in `vim.lsp` (no mandatory `nvim-lspconfig`):
  completion, hover, signature help, conservative diagnostics, navigation,
  refactors, semantic tokens, and mini-notation assistance.
- **Hidden runtime** — a local Node helper owns a headless Chromium running
  `@strudel/web`, Web Audio, `@strudel/draw`, and Hydra. No browser window needs
  to be opened, focused, or managed. Audio starts only after explicit,
  per-session consent.
- **Visuals in Neovim (image-only)** — real `@strudel/draw` canvas PNG frames
  are rendered inline under the evaluated code line by `vim.ui.img`, one per
  graphics call (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`,
  `_spectrum`, `_animate`). No text/ASCII renderer, managed window, layout, or
  backend fallback exists. If `vim.ui.img` cannot render, one notice is shown,
  no visual is drawn, and audio is unaffected ([ADR-0041](docs/adr/0041-image-only-inline-visuals.md)).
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
| Neovim | 0.11+ with built-in `vim.lsp` |
| Tree-sitter runtime | ABI 15 |
| LSP server | `strudel-lsp-server@1.5.0`; it requires Node `^24 \|\| ^26` and npm `>=11 <12` |
| Parser | `tree-sitter-strudel@2.1.1` (language `strudel`, scope `source.strdl`) |
| Runtime/visuals (optional) | Local Node helper, headless CDP-capable Chromium; inline visuals need Neovim 0.13+ `vim.ui.img` and a Kitty-protocol terminal (in tmux, `allow-passthrough on` is required); no text fallback |
| Snippets (optional) | `telescope.nvim`; otherwise the built-in fallback picker is used |
| Platforms | Linux and macOS first; Windows later / best-effort |

Editing, Tree-sitter, and LSP all work without the runtime helper, `vim.ui.img`,
or Telescope. Audio does not require visuals. CI targets Node 24; Node 26 and
nightly Neovim are opt-in advisory jobs.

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
`npm install --global strudel-lsp-server@1.5.0`, or run the opt-in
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
7. Inline visuals are off by default, so `:StrdlEval` is audio-only. Run
   `:StrdlVisual on` (bare `:StrdlVisual` toggles, `:StrdlVisual off` disables
   and clears images), then evaluate code containing a graphics call such as
   `note("c4 e4")._pianoroll()`; the real canvas frame appears inline under the
   evaluated line when `vim.ui.img` is configured. `<leader>sv` toggles the
   same state. `:StrdlVisualStop`, `:StrdlVisualSummary`, and
   `:StrdlVisualSnapshot` remain retired no-ops that only print guidance; there
   is no text fallback. For a one-command first set, `:StrdlGo` enables visuals,
   starts the runtime, grants audio, and evaluates the whole buffer in that
   order; a failed stage stops the chain.
8. Browse the bundled snippets adapted from the official Strudel docs with
   `<leader>sn`, `:StrdlSnippets`, or
   `:Telescope strdl snippets`; local files, network maps and sample snippets
   with `:StrdlSamples [filter]` or `:Telescope strdl samples`. Picking never
   evaluates or fetches.
9. Open `:StrdlTutorial` for the offline command and shortcut cheatsheet (the
   sidebar's Tutorial row shows it in a float) or bare `:Strdl` for the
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
| `:StrdlGo` | One-command first set: visuals on, start, audio consent, buffer eval |
| `:StrdlVisual [on\|off\|toggle]` | Enable/disable/toggle inline image visuals; eval is audio-only while off |
| `:StrdlVisualStop [source]` / `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Retired no-ops (image-only guidance; no summary or PNG) |
| `:StrdlExportWav [path]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Explicit local exports |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | Explicit external I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers (Telescope or fallback) |
| `:StrdlToggleAutoEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance / health |
| `:StrdlPerf` / `:StrdlTutorial` / `:StrdlBootstrap` | Advisory metrics / command and shortcut cheatsheet / opt-in tooling |

Default keymaps are leader-scoped (`<leader>s`). The core mappings are
`<leader>se` (auto eval), `<leader>sE` (buffer eval), `<leader>sS` (stop),
`<leader>sH` (panic), `<leader>st` (prefill tempo), `<leader>sm` (mute),
`<leader>sd` (diagnostics), `<leader>sa` (auto-eval), `<leader>sg` (`:StrdlGo`),
`<leader>sv` (compatibility toggle for inline visuals), `<leader>sn` (snippets),
and `<leader>sb` (open and focus the sidebar).
These buffer-local mappings take precedence over other mappings while a
Strudel buffer is active, including conflicting buffer-local ones. Opt-in
`ic`/`ac` text objects keep their own non-clobbering policy. Neovim's `gr*`
family is left alone; `K` and `gd` are added only when the LSP advertises
support. Set `keymaps.enable = false` to disable all default mappings.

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
    eval = { auto_eval_mode = 'refresh_only', on_save = true },
  },
  visual = { inline = { image_backend = 'vim.ui.img' } },
  snippets = { dirs = {}, builtin = true },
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
- [Architecture decision records](docs/adr/README.md) — design decisions and rationale, including [ADR-0041](docs/adr/0041-image-only-inline-visuals.md) (image-only visuals)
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

Required CI runs `node scripts/ci-make.mjs verify` on Linux and macOS with
Neovim 0.11 and stable using Node 24; nightly Neovim, Node 26, and Windows are
advisory. The wrapper sets `NO_COLOR=1` in Node's environment instead of using
shell-specific env-assignment syntax, so the same command works in PowerShell.
Test output is colorized by default; set `NO_COLOR=1` or `STRDL_NO_COLOR=1` to
disable ANSI color. Contributor and agent workflow rules are in
[`AGENTS.md`](AGENTS.md).

## License

AGPL-3.0. See [`LICENSE`](LICENSE). Bundled helper package licenses are audited
in [ADR-0025](docs/adr/0025-license-and-provenance-audit.md);
`strudel-atlas` is not redistributed here.
