# strdl.nvim

Neovim integration for [Strudel](https://codeberg.org/uzu/strudel) live coding —
with no visible browser window.

`strdl.nvim` is an editor integration and runtime client, not a language server.
It brings Tree-sitter editing, the published Strudel language server, a hidden
Node + Chromium engine, image-only inline visuals, and an offline Strudel
reference sidebar into Neovim. It is local-first and emits no telemetry:
composition text, frames, diagnostics, events, and timing data stay on your
machine.

**Status and pins:** see [`docs/RELEASE.md`](docs/RELEASE.md); user-visible
changes are in [`CHANGELOG.md`](CHANGELOG.md).

> This project is unofficial and is not endorsed by the Strudel maintainers.
> The name `strdl.nvim` avoids the existing `gruvw/strudel.nvim` and Strudel's
> unofficial-name guidance. Lua module: `strdl`.

## Features

- **Editing** — filetype `strudel` for `.strudel` / `.strdl`, ABI 15 Tree-sitter
  highlighting with the official queries, folds, and incremental selection.
- **Language server** — the published
  [`strudel-lsp-server@1.9.4`](https://github.com/PedroZappa/strudel-lsp-server)
  over stdio through built-in `vim.lsp` (no mandatory `nvim-lspconfig`):
  completion, hover, signature help, conservative diagnostics, navigation,
  refactors, semantic tokens, completion-on-typing, and mini-notation
  assistance.
- **Hidden runtime** — a local Node helper owns a headless Chromium running
  `@strudel/web`, Web Audio, `@strudel/draw`, and Hydra. No browser window needs
  to be opened, focused, or managed. Audio starts only after explicit,
  per-session consent.
- **Visuals in Neovim (image-only)** — real `@strudel/draw` canvas PNG frames
  are rendered inline under the evaluated code line by `vim.ui.img`, one per
  graphics call (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`,
  `_spectrum`, `_animate`). The sounding mini-notation token is decorated in
  the source buffer while visuals are on. No text/ASCII renderer or backend
  fallback exists. An opt-in Hydra presentation draws inline or as a
  window-sized background behind text
  ([ADR-0060](docs/adr/0060-hydra-background-presentation.md)). The
  underscoreless REPL methods (`pianoroll()`, `punchcard()`, `wordfall()`,
  `spiral()`, `pitchwheel()`, `scope()`, `fscope()`, `spectrum()`, `animate()`)
  render as full-window backgrounds behind text through `vim.ui.img`
  ([ADR-0068](docs/adr/0068-full-window-draw-background.md)); opt-in human walk
  via `make full-window-wizard`. If `vim.ui.img` cannot render, one notice is
  shown, no visual is drawn, and audio is unaffected
  ([ADR-0041](docs/adr/0041-image-only-inline-visuals.md),
  [ADR-0044](docs/adr/0044-native-image-backend.md)).
- **Live sliders** — `slider(value, min, max, step)` renders an inline
  virtual-text bar in your buffer without mutating it; `<Left>` /`<Right>` on
  the
  slider line push live values to the hidden engine so a playing set responds
  without re-evaluation (ADR-0070). `:StrdlSlider` toggles the controls; mouse
  dragging is enabled by default and can be disabled with
  `visual.slider.mouse = false` (ADR-0088).
- **Completion and readability** — built-in identifier completion, widget
  option-key suggestions inside `{ ... }`, and opt-in `visual.background` scrim
  and high-contrast profile for full-window backgrounds (ADR-0079, ADR-0080).
- **Explicit opt-in engine surfaces** — `runtime.network.websocket` for bounded
  `websocket(addr)` signals (ADR-0076), user-supplied loopback soundfonts
  (runtime.engine.soundfonts), and `:StrdlEnableAudioCapture` for explicit
  per-session audio device enumeration (ADR-0072); all default off.
- **Sidebar and offline reference** — a five-tab `strdl://sidebar`
  (`patterns`, `sounds`, `reference`, `settings`, `export`) with a trusted
  workspace tree, local git and diagnostic markers, sound and map browsing,
  deduplicated live runtime status, and session-only settings; enter it with
  `:StrdlSidebar` or `<leader>sb`. `:StrdlConsole` toggles a bottom-right float
  streaming live console output.
  Method docs come from a bundled offline dataset, so `:StrdlReference` and the
  opt-in editor reference hover work without a network connection or a
  third-party plugin. Picking an example never evaluates it.
- **Safe evaluation** — whole-buffer default with explicit fragments, bounded
  history, latest-only coalescing, parse/size safety, and non-modal feedback.
- **Snippets and samples** — optional `:Telescope strdl snippets` / `samples`
  pickers with action-identical `vim.ui.select` fallbacks; picking never
  evaluates code.
- **Explicit local I/O** — opt-in WAV/PNG/JSONL export under a configured
  directory, local preview of exported PNG (`vim.ui.img`) and WAV
  (consent-gated), plus opt-in OSC and WebMIDI. Seven Strudel sample maps load
  from `raw.githubusercontent.com` at engine startup unless
  `runtime.network.sample_maps = false`; no composition text or telemetry is
  sent.

## Requirements

| Component | Requirement |
| --- | --- |
| Neovim | 0.11+ with built-in `vim.lsp` |
| Tree-sitter runtime | ABI 15 |
| LSP server | `strudel-lsp-server@1.9.4`; it requires Node `^24 \|\| ^26` and npm `>=11 <12` |
| Parser | `tree-sitter-strudel@3.0.2` (language `strudel`, scope `source.strdl`); `:StrdlBootstrap` also needs the `tree-sitter` CLI `>= 0.25` and `tar` |
| Runtime/visuals (optional) | Local Node helper and headless CDP-capable Chromium on `PATH` (or `runtime.engine.chromium`); inline visuals need Neovim 0.13+ `vim.ui.img` and a Kitty-protocol terminal (Ghostty + tmux verified; in tmux `allow-passthrough on` is required); no text fallback |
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

**One-step setup:** run `:StrdlBootstrap` once in Neovim. It asks for
confirmation (showing every command and target) and installs whatever is
missing: `strudel-lsp-server@1.9.4` into `stdpath('data')/strdl/npm`,
`tree-sitter-strudel@3.0.2`, and the hidden-runtime helper dependencies
(`playwright-core@1.65.1`) into `runtime-helper/node_modules`. The `build` /
`run` recipe above pre-installs helper dependencies at package-manager time, so
`:StrdlBootstrap` then only handles LSP/parser. If the plugin directory is
read-only, helper dependencies are skipped with a warning and
`:StrdlInstallRuntime` remains available as a helper-only command.

For manual installs, run `:helptags doc` (or `make docs-tags`) so `:help strdl`
resolves. Full options, offline installs, and source checkouts are in the
[User Manual](docs/USER_MANUAL.md#3-installation-and-first-time-setup) and
[Development and testing](docs/DEVELOPMENT.md).

## Quick start

1. **Check prerequisites:** Neovim 0.11+, Node `^24 || ^26`, npm `>=11 <12`,
   and a local Chromium. Visuals additionally need Neovim 0.13+, `vim.ui.img`,
   and a Kitty-protocol terminal (with `allow-passthrough on` in tmux). On
   Neovim 0.11/0.12 or a non-Kitty terminal there is one notice and zero
   visuals — no text fallback; audio is unaffected.
2. **Install tooling:** add the plugin with the `build` recipe above (optional
   pre-install of helper deps), then run `:StrdlBootstrap` once on a fresh
   machine to install any missing LSP, parser and helper dependencies. It asks
   for confirmation and needs network access plus the `tree-sitter` CLI and
   `tar` for parser builds.
3. **Verify:** run `:checkhealth strdl` and clear any WARN lines before
   starting the runtime.
4. **First sound:** open a `.strudel` file and run `:StrdlGo` (or `<leader>sg`),
   which starts the hidden runtime, grants per-session audio consent, enables
   inline visuals, and evaluates the buffer. For manual control, run
   `:StrdlStart`, then `:StrdlEnableAudio`, then `:StrdlEval`; without consent
   an evaluation only refreshes visuals and plays no sound. `:StrdlStop` stops
   playback and `:StrdlPanic` is the safety barrier.
5. **First visual:** with visuals on (`:StrdlVisual on`), evaluate
   `note("c4 e4")._pianoroll()`. The PNG frame appears inline under the code
   line through `vim.ui.img`; if rendering fails, audio still plays and one
   notice is shown.
6. **Explore:** use `K` / `gd` / `grr` for LSP navigation, `:StrdlSidebar` or
   `<leader>sb` for resources, `:StrdlSnippets` / `:StrdlSamples` for pickers,
   and `:StrdlTutorial` for the in-editor cheatsheet.

The [User Manual](docs/USER_MANUAL.md) covers consent rules, exports, I/O
opt-ins, and the full workflow; [`:help strdl.txt`](doc/strdl.txt) is the
exhaustive reference.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| No audio after `:StrdlStart` | `:StrdlEnableAudio` grants consent for this session; if still silent after granting, `:StrdlQuit` then `:StrdlStart` restarts Chromium without the browser-level mute flag |
| `s("bd")` is silent, synth patterns work | Sample maps load over the network; check connectivity to `raw.githubusercontent.com` and look for `sample_maps_network` / `sample_map_unavailable` in `:StrdlLogs`. Set `runtime.network.sample_maps = false` for offline use (synth sounds still work) |
| No inline image but audio works | Check `:StrdlVisual on`, `vim.ui.img` (Neovim 0.13+), Kitty graphics, and tmux `allow-passthrough on`; see `:checkhealth strdl` and [`:help strdl-visual`](doc/strdl.txt) |
| Helper or Chromium missing | Run `:StrdlBootstrap` (or helper-only `:StrdlInstallRuntime`), make Chromium available on `PATH` or set `runtime.engine.chromium`, then re-run `:checkhealth strdl` |
| LSP or parser pin mismatch | Run `:StrdlBootstrap`; version validation rejects anything other than `1.9.4` / `3.0.2`. Avoid hardcoding older `lsp.pin` / `parser.pin` values in your config — omit them to use the current pins |
| Completion does not trigger while typing | Built-in identifier completion triggers on prefixes of 2+ chars (`lsp.completion.identifier_trigger = true` by default); `<C-x><C-o>` invokes omnifunc manually, `<C-s>` signature help; check `:checkhealth strdl` for competing engines or an overridden `omnifunc` |
| False `unknown-global` / `unknown-pattern-method` on valid code | LSP `1.9.4` catalog gaps (R-117; R-144 closed): curated defaults downgrade catalog noise to hints for runtime-injected names; silence further via `lsp.settings.strudelLsp.diagnostics.severity` or `:StrdlDiagnostics mute`. Real `syntax-error` diagnostics, including on `%`, `??`, `&&`, `||`, `?.` and non-ASCII identifiers, are no longer filtered |

## Command summary

All 61 `:Strdl*` commands are thin wrappers over the Lua API; see the
[User Manual](docs/USER_MANUAL.md#12-commands-keymaps-and-lua-api) and
[`:help strdl-commands`](doc/strdl.txt) for the full tables.

| Command | Purpose |
| --- | --- |
| `:Strdl` / `:StrdlInfo` | Dashboard / combined status |
| `:StrdlSidebar [section\|word]` / `:StrdlReference [filter]` | Tabbed resource sidebar / offline reference picker |
| `:StrdlNew` | Open a new unnamed Strudel buffer in the current window and `:lcd` to the Strudel Vault so `:w <name>.strdl` saves there |
| `:StrdlMetadata` | Add or update the `@strdl` title/tags/description header |
| `:StrdlScaffold` | Insert a C major / 120 BPM decoupled motif/voice `arrange` scaffold with a studio mixer over its tracks |
| `:StrdlScaffoldWizard` | Prompt for style, instrument preset picks, section names, key, mode, motif style, BPM, meter, instruments and optional layers, then insert |
| `:StrdlScaffoldRetune` | Retune key and tempo of an existing scaffold without editing its motifs |
| `:StrdlScaffoldTempo {bpm}` | Set only the scaffold BPM constant without prompts |
| `:StrdlScaffoldLayer {layer} [on\|off\|toggle]` | Mute/unmute drums, bass, synth, counter, chords or all without prompts |
| `:StrdlScaffoldHarmony` | Cycle the scaffold chord progression formula in place |
| `:StrdlScaffoldSection [cycle]` | Report the live `arrange` section, or for an explicit cycle |
| `:StrdlEffect [chain] [static\|sliders]` | Apply/toggle a vetted effect chain on the instrument under the cursor |
| `:StrdlMixer [preset\|off\|toggle] [static\|sliders\|toggle]` | Apply, refresh, toggle sliders/static or toggle/remove an opt-in global mixer of shared effect buses |
| `:StrdlMixerBus [effect]` | Add a vetted effect bus wired to every track in the mixer (fuzzy picker with no argument) |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `buffer` (default), `node`, `line`, `selection`, or `mini` |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | Playback control |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Tempo / mute |
| `:StrdlStart` / `:StrdlQuit` / `:StrdlConnect` / `:StrdlDisconnect` | Session lifecycle |
| `:StrdlEnableAudio` | Per-session audio consent |
| `:StrdlGo` | One-command first set: visuals on, start, audio consent, buffer eval |
| `:StrdlVisual [on\|off\|toggle]` / `:StrdlVisual hydra [background]` | Inline image visuals (off = audio-only) / opt-in Hydra presentation |
| `:StrdlSlider` | Toggle inline live slider controls (`<Left>`/`<Right>` on a slider line) |
| `:StrdlEnableAudioCapture` | Per-session consent for hidden-page audio device enumeration (R-130) |
| `:StrdlVisualStop [source]` / `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Retired no-ops (image-only guidance; no summary or PNG) |
| `:StrdlExportWav [path] [key=value ...]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Explicit local exports; WAV accepts bounded render knobs |
| `:StrdlPreview [path]` | Preview an exported PNG (`vim.ui.img`) or WAV (consent-gated) locally |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | Explicit external I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers (Telescope or fallback) |
| `:StrdlVoices [insert|swap|preview] [filter]` | Offline name-only `s("...")` fuzzy-float voice picker with cursor-derived default action |
| `:StrdlToggleAutoEval` / `:StrdlToggleSaveEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback and save-triggered eval toggle |
| `:StrdlConsole` | Toggle the bottom-right float streaming live console output |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance / health |
| `:StrdlPerf` / `:StrdlTutorial` / `:StrdlBootstrap` | Advisory metrics / cheatsheet / opt-in LSP and parser install |
| `:StrdlInstallRuntime` | Opt-in hidden-runtime helper dependencies install |
| `:StrdlMcpLookup <query>` / `:StrdlMcpInspect <source>` / `:StrdlMcpDoc <id\|uri>` | Read-only lookup / parse / full guide prose via the opt-in local MCP client |
| `:StrdlGrantMcpEval` / `:StrdlRevokeMcpEval` | Grant/revoke short-lived muted runtime evaluation to `strudel-mcp` (ADR-0083, default off) |

Default keymaps are leader-scoped (`<leader>s`): `<leader>se` (auto eval),
`<leader>sE` (buffer eval), `<leader>sS` (stop), `<leader>sH` (panic),
`<leader>st` (prefill tempo), `<leader>sm` (mute), `<leader>sd` (diagnostics),
`<leader>sa` (auto-eval), `<leader>ss` (start and grant audio), `<leader>sl`
(start with audio and visuals), `<leader>sg` (`:StrdlGo`), `<leader>sv` (toggle
visuals), `<leader>sn` (snippets), `<leader>sM` (metadata), `<leader>sC`
(scaffold), `<leader>sW` (song setup wizard), `<leader>sU` (retune scaffold),
and `<leader>sb` (sidebar).
These are buffer-local and take precedence over conflicting mappings in a
Strudel buffer; `ic` /`ac` text
objects are opt-in and non-clobbering.
Neovim 0.11+ built-in `grr`, `grn`, `gra`, `gO` and insert-mode `<C-s>` are
left untouched; the plugin adds capability-gated `K`, `gd`, and leader LSP
aliases (`<leader>sh`, `si`, `sr`, `sc`, `sy`, `sY`, `sx`, `sF`, `sci`, `sco`).
Set `keymaps.enable = false` to disable all default mappings.

## Configuration

Configure once at startup through your plugin manager's `opts`, or with
`require('strdl').setup(opts)`. The minimum is the schema version; omitting it
warns once at startup and defaults to `1`, and everything else has a working
default:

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
v1.x; `:Strdl*` commands and canonical `strdl.*` functions follow the API
tiers in [ADR-0024](docs/adr/0024-v1-api-stability.md). No existing command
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
