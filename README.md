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
| LSP server | `strudel-lsp-server@1.5.0`; it requires Node `^24 \|\| ^26` and npm `>=11 <12` |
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
  -- ftdetect must run before FileType; do not lazy-load on FileType alone.
  lazy = false,
  -- lazy runs build on install and update. Helper deps are gitignored, so a
  -- plain clone cannot start the hidden Chromium runtime.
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

Manually: clone this repository into a directory on `runtimepath` and call
`require('strdl').setup({ config_version = 1 })`.

Install the language server separately with
`npm install --global strudel-lsp-server@1.5.0`, or run the opt-in
`:StrdlBootstrap` command. It asks for confirmation, then installs the pinned
server under `stdpath('data')/strdl/npm` plus the pinned parser, without
touching global npm. An existing ABI 15 parser is detected automatically; to
build the pinned one set `parser.auto_install = true` or call
`require('strdl.ts').install()`. Nothing is downloaded or built during
`setup()`, and audio still needs `:StrdlEnableAudio` each session.

The `build` / `run` steps above install the hidden-runtime Node dependencies
from `runtime-helper/package-lock.json` on install and update. Without them,
run one command from the plugin directory: `npm ci --prefix runtime-helper`
(or `make install-runtime` in a source checkout). `:StrdlBootstrap` covers only
the language server and parser; it never installs helper dependencies. The
hidden runtime also needs a local Chromium on `PATH`. Editing, Tree-sitter,
LSP, the sidebar, and the offline reference work without any of it. Run
`:checkhealth strdl` to see missing helper dependencies before the first set.
From inside Neovim, `:StrdlInstallRuntime` runs that install after a
confirmation showing the exact command; it never runs from `setup()` or the
test gate. It is needed only for audio and inline visuals, not for editing or
LSP.

Installing from a source checkout (helper dependencies, vendored assets, help
tags) and running the test suite are covered in
[Development and testing](docs/DEVELOPMENT.md).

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
   stop, and hush. Auto-eval is `refresh_only` by default and cannot start a
   set.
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
   evaluates or fetches. Add or update a `// @strdl title|tags|description`
   header with `:StrdlMetadata` / `<leader>sM`; the edit is one undo step and
   never evaluates.
9. Open `:StrdlSidebar` (or `<leader>sb`) for the tabbed resource sidebar,
   `:StrdlReference [filter]` to search the offline method reference, or
   `:StrdlTutorial` for the command and shortcut cheatsheet (the sidebar's
   Tutorial row shows it in a float). Bare `:Strdl` opens the dashboard and
   `:StrdlPerf` shows advisory budgets and counters.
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
| `:StrdlSidebar [section\|word]` / `:StrdlReference [filter]` | Tabbed resource sidebar / offline reference picker |
| `:StrdlMetadata` | Add or update the `@strdl` title/tags/description header |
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
| `:StrdlToggleAutoEval` / `:StrdlToggleSaveEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback and save-triggered eval toggle |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance / health |
| `:StrdlPerf` / `:StrdlTutorial` / `:StrdlBootstrap` | Advisory metrics / command and shortcut cheatsheet / opt-in tooling |

Default keymaps are leader-scoped (`<leader>s`): `<leader>se` (auto eval),
`<leader>sE` (buffer eval), `<leader>sS` (stop), `<leader>sH` (panic),
`<leader>st` (prefill tempo), `<leader>sm` (mute), `<leader>sd` (diagnostics),
`<leader>sa` (auto-eval), `<leader>ss` (start and grant audio), `<leader>sl`
(start with audio and visuals), `<leader>sg` (`:StrdlGo`), `<leader>sv` (toggle
visuals), `<leader>sn` (snippets), `<leader>sM` (metadata), and `<leader>sb`
(sidebar). These are buffer-local and take precedence over conflicting mappings
in a Strudel buffer; `ic` /`ac` text objects are opt-in and non-clobbering.
Neovim's `gr*` family is left alone; `K` and `gd` are added only when the LSP
advertises support, along with `grr`, `grn`, `gra`, `gO` and insert-mode
`<C-s>`.
Set `keymaps.enable = false` to disable all default mappings. The full command
and Lua API tables are in the
[User Manual](docs/USER_MANUAL.md#12-commands-keymaps-and-lua-api)
and [`:help strdl-commands`](doc/strdl.txt).

## Configuration

Configure once at startup through your plugin manager's `opts`, or with
`require('strdl').setup(opts)`. Every available option is shown below with its
default; change only what you need.

```lua
require('strdl').setup({
  config_version = 1,
  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    pin = '2.1.1',
    language = 'strudel',
    scope = 'source.strdl',
    auto_install = false,
  },

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.5.0',
    root_markers = { 'package.json', '.git' },
    settings = {
      strudelLsp = {
        diagnostics = { enabled = true, severity = {} },
        inlayHints = { enabled = false },
      },
    },
    completion = { autotrigger = true },
    semantic_tokens = true,
    folding = 'treesitter',
  },

  debug = { enable = false, level = 'info', include_code = false },

  runtime = {
    enable = true,
    provider = 'headless', -- 'headless' | 'custom' | 'noop'
    default_session = 'default',
    protocol = 'strdl/1',
    auto_connect = true,
    reconnect = true,
    timeout_ms = 10000,
    auto_eval = false,
    helper = false, -- false | { path = string }
    adapter = false, -- false | user-supplied provider table
    engine = {
      mode = 'hidden',
      url = false,
      chromium = false,
      launch_args = {},
      cdp_port = 0,
      autoplay_gesture = false, -- false | 'prompt'
      headless_browser = true,
    },
    eval = {
      fragment_context = 'definitions', -- 'none' | 'definitions' | 'full'
      autostart = true,
      should_hush = { buffer = true, fragment = false },
      auto_eval_mode = 'refresh_only', -- 'refresh_only' | 'autostart'
      on_save = true,
      in_flight = 'latest',
      debounce_ms = 250,
    },
    history = { max_entries = 200 },
    safety = { require_parse_ok = true, max_code_bytes = 65536 },
    performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true },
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
  },

  visual = {
    enable = false,
    inline = { image_backend = 'vim.ui.img' },
    image = { fps = 12, max_frame_bytes = 1048576 },
    source_highlight = {
      enable = true,
      highlight = 'StrdlVisualSource',
      max_entries = 256,
      fps = 30,
    },
  },

  snippets = { dirs = {}, builtin = true, trust_external = 'warn' },
  workspace = {
    config_file = '.strdl/config.json',
    sample_root = 'samples',
    store_state = true,
  },
  session = { persist = false },

  reference = {
    sidebar = {
      enable = true,
      width = 54,
      follow_cursor = true,
      default_section = 'reference',
      icons = true,
      relative_numbers = true,
    },
  },

  editor = {
    enable = false,
    providers = {
      lsp = true,
      treesitter = true,
      inspector = false,
      formatter = false,
      reference = false,
    },
    runtime_visual = true,
    navigation = false,
    documentation = false,
    semantic_highlights = false,
    panels = false,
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

Accepted values, forwarding rules, project-config precedence, and migration
notes are in the [User Manual](docs/USER_MANUAL.md#11-configuration),
[`:help strdl-configuration`](doc/strdl.txt), and
[`docs/PLUGIN_SKELETON.md`](docs/PLUGIN_SKELETON.md).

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

AGPL-3.0. See [`LICENSE`](LICENSE). Bundled helper package licenses are audited
in [ADR-0025](docs/adr/0025-license-and-provenance-audit.md);
`strudel-atlas` is not redistributed here.
