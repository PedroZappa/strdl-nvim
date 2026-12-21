# strdl.nvim

Neovim integration for [Strudel](https://codeberg.org/uzu/strudel) live coding —
with no visible browser window.

`strdl.nvim` is an editor integration and runtime client, not a language server.
It brings Tree-sitter editing, the published Strudel language server, a hidden
Node + Chromium engine, image-only inline visuals, and an offline Strudel
reference sidebar into Neovim. It is local-first and emits no telemetry:
composition text, frames, diagnostics, events, and timing data stay on your
machine.

**Status:** `v1.0.1` is the current release; `v1.0.0`, `v0.2.0` and `v0.1.0` are
tagged. Pins and release gates are in [`CHANGELOG.md`](CHANGELOG.md) and
[`docs/RELEASE.md`](docs/RELEASE.md).

> This project is unofficial and is not endorsed by the Strudel maintainers.
> The name `strdl.nvim` avoids the existing `gruvw/strudel.nvim` and Strudel's
> unofficial-name guidance. Lua module: `strdl`.

## Features

- **Editing** — filetype `strudel` for `.strudel` / `.strdl`, ABI 15 Tree-sitter
  highlighting with the official queries, folds, and incremental selection.
- **Language server** — the published
  [`strudel-lsp-server@1.6.0`](https://github.com/PedroZappa/strudel-lsp-server)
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
  `_spectrum`, `_animate`). The sounding mini-notation token is decorated in
  the source buffer while visuals are on. No text/ASCII renderer, managed
  window, layout, or backend fallback exists. If `vim.ui.img` cannot render,
  one notice is shown, no visual is drawn, and audio is unaffected
  ([ADR-0041](docs/adr/0041-image-only-inline-visuals.md),
  [ADR-0044](docs/adr/0044-native-image-backend.md)).
- **Sidebar and offline reference** — a five-tab `strdl://sidebar`
  (`patterns`, `sounds`, `reference`, `console`, `settings`) with a trusted
  workspace tree, local git and diagnostic markers, sound and map browsing,
  and session-only settings; enter it with `:StrdlSidebar` or `<leader>sb`.
  Method docs come from a bundled offline dataset, so `:StrdlReference` and the
  opt-in editor reference hover work without a network connection or a
  third-party plugin. Picking an example never evaluates it.
- **Safe evaluation** — whole-buffer default with explicit fragments, bounded
  history, latest-only coalescing, parse/size safety, and non-modal feedback.
- **Snippets and samples** — optional `:Telescope strdl snippets` / `samples`
  pickers with action-identical `vim.ui.select` fallbacks; picking never
  evaluates code.
- **Explicit local I/O** — opt-in WAV/PNG/JSONL export under a configured
  directory, plus opt-in OSC and WebMIDI. Nothing records or connects
  implicitly.

## Requirements

| Component | Requirement |
| --- | --- |
| Neovim | 0.11+ with built-in `vim.lsp` |
| Tree-sitter runtime | ABI 15 |
| LSP server | `strudel-lsp-server@1.6.0`; it requires Node `^24 \|\| ^26` and npm `>=11 <12` |
| Parser | `tree-sitter-strudel@2.1.1` (language `strudel`, scope `source.strdl`) |
| Runtime/visuals (optional) | Local Node helper, headless CDP-capable Chromium; inline visuals need Neovim 0.13+ `vim.ui.img` and a terminal with Kitty graphics support (Ghostty + tmux verified; other terminals best-effort, and in tmux `allow-passthrough on` is required); no text fallback |
| Snippets (optional) | `telescope.nvim`; otherwise the built-in fallback picker is used |
| Platforms | Linux and macOS first; Windows later / best-effort |

Editing, Tree-sitter, and LSP all work without the runtime helper, `vim.ui.img`,
or Telescope. The sidebar needs no third-party plugin or image backend, and
audio does not require visuals.

## Installation

With lazy.nvim:

```lua
{
  'PedroZappa/strdl-nvim',
  lazy = false, -- ftdetect must run before FileType
  build = 'npm ci --prefix runtime-helper',
  opts = { config_version = 1 },
}
```

With packer.nvim:

```lua
use({
  'PedroZappa/strdl-nvim',
  run = 'npm ci --prefix runtime-helper',
  config = function()
    require('strdl').setup({ config_version = 1 })
  end,
})
```

Manually: clone onto `runtimepath` and call
`require('strdl').setup({ config_version = 1 })`.

Install the language server with `:StrdlBootstrap` or
`npm install --global strudel-lsp-server@1.6.0`.

**Before using audio, `:StrdlGo`, or inline visuals, run `:StrdlInstallRuntime`
once in Neovim** unless the `build`/`run` step above already installed the
helper dependencies. It asks for confirmation, runs `npm ci --prefix
runtime-helper` in the plugin directory, and verifies `playwright-core`.
Editing, LSP, and the sidebar work without it. Run `:checkhealth strdl` to see
whether anything is still missing.

Parser setup, helper assets, source checkouts, and the full first-time flow
are in the
[User Manual](docs/USER_MANUAL.md#3-installation-and-first-time-setup) and
[Development and testing](docs/DEVELOPMENT.md).

## Quick start

1. Install as above, run `:StrdlInstallRuntime` once if your package manager
   did not run the build step, then `:StrdlBootstrap` on a fresh machine and
   `:checkhealth strdl`.
2. Open a `.strudel` file. Use `K` / `gd` / `grr` for LSP navigation and
   `:StrdlEval` / `<leader>se` to evaluate; `:StrdlStop` stops.
3. Run `:StrdlEnableAudio` for sound, or `:StrdlGo` to start the runtime, grant
   audio, enable visuals, and evaluate in one command.
4. Turn on visuals with `:StrdlVisual on` and evaluate a graphics call such as
   `note("c4 e4")._pianoroll()`. Visuals are image-only via `vim.ui.img`.
5. Explore `:StrdlSidebar`, `:StrdlSnippets`, `:StrdlSamples`, and
   `:StrdlTutorial`. Add metadata with `:StrdlMetadata` or a song scaffold with
   `:StrdlScaffold`.

The [User Manual](docs/USER_MANUAL.md) covers consent rules, exports, I/O
opt-ins, and the full workflow; [`:help strdl.txt`](doc/strdl.txt) is the
exhaustive reference.

## Command summary

| Command | Purpose |
| --- | --- |
| `:Strdl` / `:StrdlInfo` | Dashboard / combined status |
| `:StrdlSidebar [section\|word]` / `:StrdlReference [filter]` | Tabbed resource sidebar / offline reference picker |
| `:StrdlMetadata` | Add or update the `@strdl` title/tags/description header |
| `:StrdlScaffold` | Insert an intro/verse/chorus/outro `arrange` scaffold |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `node`, `line`, `selection`, or `buffer` (default: buffer) |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | Playback control |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Tempo / mute |
| `:StrdlStart` / `:StrdlQuit` / `:StrdlConnect` / `:StrdlDisconnect` | Session lifecycle |
| `:StrdlEnableAudio` | Per-session audio consent |
| `:StrdlGo` | One-command first set: visuals on, start, audio consent, buffer eval |
| `:StrdlVisual [on\|off\|toggle]` | Enable/disable/toggle inline image visuals; eval is audio-only while off |
| `:StrdlVisualStop [source]` / `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Retired no-ops (image-only guidance; no summary or PNG) |
| `:StrdlExportWav [path] [key=value ...]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Explicit local exports; WAV accepts bounded render knobs |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | Explicit external I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers (Telescope or fallback) |
| `:StrdlToggleAutoEval` / `:StrdlToggleSaveEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback and save-triggered eval toggle |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance / health |
| `:StrdlPerf` / `:StrdlTutorial` / `:StrdlBootstrap` | Advisory metrics / command and shortcut cheatsheet / opt-in tooling |

Default keymaps are leader-scoped (`<leader>s`): `<leader>se` (auto eval),
`<leader>sE` (buffer eval), `<leader>sS` (stop), `<leader>sH` (panic),
`<leader>st` (prefill tempo), `<leader>sm` (mute), `<leader>sd` (diagnostics),
`<leader>sa` (auto-eval), `<leader>ss` (start and grant audio), `<leader>sl`
(start with audio and visuals), `<leader>sg` (`:StrdlGo`), `<leader>sv` (toggle
visuals), `<leader>sn` (snippets), `<leader>sM` (metadata), `<leader>sC`
(scaffold), and `<leader>sb` (sidebar). These are buffer-local and take
precedence over conflicting mappings in a Strudel buffer; `ic` /`ac` text
objects are opt-in and non-clobbering.
Neovim's `gr*` family is left alone; `K` and `gd` are added only when the LSP
advertises support, along with `grr`, `grn`, `gra`, `gO` and insert-mode
`<C-s>`.
Set `keymaps.enable = false` to disable all default mappings. The full command
and Lua API tables are in the
[User Manual](docs/USER_MANUAL.md#12-commands-keymaps-and-lua-api)
and [`:help strdl-commands`](doc/strdl.txt).

## Configuration

Configure once at startup through your plugin manager's `opts`, or with
`require('strdl').setup(opts)`. The minimum is the schema version; everything
else has a working default:

```lua
require('strdl').setup({ config_version = 1 })
```

The full schema is in the [User Manual](docs/USER_MANUAL.md#11-configuration).
It covers LSP, parser, runtime, visual, snippet, workspace, and UI options.
Accepted values, forwarding rules, project-config precedence, and migration
notes are there too, alongside [`:help strdl-configuration`](doc/strdl.txt)
and [`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md).

## Stability and upgrades

`config_version = 1` and the `strdl/1` helper envelope are stable across
v0.x → v1.0.0; `:Strdl*` commands and canonical `strdl.*` functions follow the
API tiers in [ADR-0024](docs/adr/0024-v1-api-stability.md). No existing command
was renamed. Upgrade notes — pins, bootstrap refresh, and rollback — are in
[`docs/RELEASE.md`](docs/RELEASE.md).

## Documentation

- **[User Manual](docs/USER_MANUAL.md)** — guided tour of editing, evaluation,
  sessions, visuals, snippets, export, and troubleshooting
- [Vim help reference](doc/strdl.txt) — in-editor command and API reference
- [Command reference](docs/COMMANDS.md) — command and mapping index
- [Plugin skeleton and interfaces](docs/PLUGIN_SKELETON.md) — config, API, and
  protocol contracts
- [Release notes and upgrade guide](docs/RELEASE.md) — pins, stability, and
  migration
- [Changelog](CHANGELOG.md) — user-visible changes
- [Development and testing](docs/DEVELOPMENT.md) — source checkout, test suite,
  wizards, and CI

## License

AGPL-3.0-or-later. See [`LICENSE`](LICENSE). Bundled helper package licenses
are audited in [ADR-0025](docs/adr/0025-license-and-provenance-audit.md);
`strudel-atlas` is AGPL-3.0-or-later and is not redistributed here.
