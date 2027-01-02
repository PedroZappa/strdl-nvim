# strdl.nvim User Manual

A practical guide to using `strdl.nvim` for
[Strudel](https://codeberg.org/uzu/strudel)
live coding in Neovim. This manual explains how the pieces fit together and how
to use them in a real set. For the authoritative in-editor reference, see
[`:help strdl.txt`](../doc/strdl.txt) and the
[configuration contract](PLUGIN_SKELETON.md).

> `strdl.nvim` is unofficial and is not endorsed by the Strudel maintainers.
> It is local-first: no telemetry is emitted, and composition text, frames,
> diagnostics, and timing data never leave the machine.

## Contents

1. [What strdl.nvim does](#1-what-strdlnvim-does)
2. [Requirements](#2-requirements)
3. [Installation and first-time setup](#3-installation-and-first-time-setup)
4. [Your first session](#4-your-first-session)
5. [Editing: filetype, Tree-sitter, and LSP](#5-editing-filetype-tree-sitter-and-lsp)
6. [Evaluating code](#6-evaluating-code)
7. [Runtime, sessions, and consent](#7-runtime-sessions-and-consent)
8. [Visuals inside Neovim](#8-visuals-inside-neovim)
9. [Snippets, samples, and project workspaces](#9-snippets-samples-and-project-workspaces)
10. [Capture, export, and external I/O](#10-capture-export-and-external-io)
11. [Configuration](#11-configuration)
12. [Commands, keymaps, and Lua API](#12-commands-keymaps-and-lua-api)
13. [Health and troubleshooting](#13-health-and-troubleshooting)
14. [Development and testing](#14-development-and-testing)
15. [Glossary](#15-glossary)
16. [Other documentation](#16-other-documentation)

---

## 1. What strdl.nvim does

`strdl.nvim` makes Neovim a complete Strudel environment. Five independent
layers work together:

| Layer | What it gives you | Works without the runtime helper? |
| --- | --- | --- |
| Filetype + Tree-sitter | Syntax highlighting, folds, incremental selection, eval ranges | Yes |
| Language server | Completion, hover, signature help, diagnostics, navigation, refactors | Yes |
| Headless runtime | Web Audio Strudel in a hidden Node/Chromium process | No (needed for sound) |
| In-Neovim visuals | Inline `@strudel/draw` canvas PNG frames via `vim.ui.img` | No (visuals need vim.ui.img) |
| Snippet/sample picker | Optional Telescope extension with a `vim.ui.select` fallback | Yes |

The layers degrade independently. If the runtime cannot start, editing,
highlighting, and LSP still work. If `vim.ui.img` cannot render, one notice is
shown, no visual is drawn, and audio still works. If Telescope is not installed,
the built-in fallback picker is used. There is no visible browser window in the
normal workflow, and
there is no hidden "synced composition buffer": every evaluation carries an
explicit buffer number.

### Things the plugin deliberately does not do

- It does not reimplement Strudel, its compiler, scheduler, or language server.
- It does not require you to open, focus, or manage a browser window.
- It does not auto-evaluate a picked snippet, auto-format on save, or mutate
  your composition buffer.
- It does not simulate a browser audio gesture without explicit, per-session
  consent.
- It does not send code, frames, or events to any external service.
- It does not render any visual without a working `vim.ui.img` backend. There
  is no text fallback, native grid, script, or managed visual window.

---

## 2. Requirements

| Component | Requirement | Needed for |
| --- | --- | --- |
| Neovim | 0.11+; built-in `vim.lsp` (no `nvim-lspconfig` required) | Everything |
| Tree-sitter runtime | ABI 15 | Highlighting and structure-aware eval |
| `strudel-lsp-server` | `1.9.4` over stdio | Completion, hover, diagnostics, navigation |
| Node / npm | Node `^24 \|\| ^26`, npm `>=11 <12` (required by the published server; health reports the detected versions) | Language server and runtime helper |
| `tree-sitter-strudel` parser | `3.0.2` (language `strudel`, scope `source.strdl`) | Tree-sitter highlighting |
| Chromium | Local, CDP-capable, headless-capable | Hidden runtime and capture |
| Image backend | Neovim 0.13+ `vim.ui.img` with a Kitty-protocol terminal; in tmux, `allow-passthrough on` | Inline draw canvas PNG frames |
| `telescope.nvim` | Optional | `:Telescope strdl ...` pickers |

Linux and macOS are the first-release targets. Windows is later and
best-effort. Audio and editing work even when no graphics protocol is
available; visuals do not.

Only two Tree-sitter query files ship with the plugin: `highlights.scm` and
`locals.scm`. Upstream provides no `injections.scm`, `tags.scm`, `folds.scm`, or
`indents.scm`, and the plugin does not invent them. Mini-notation stays opaque
string content; semantic meaning comes from the language server.

---

## 3. Installation and first-time setup

### 3.0 First-time checklist

1. Add the plugin (3.1).
2. **Run `:StrdlBootstrap` once** (3.2): it installs any missing LSP, parser
   and hidden-runtime helper dependencies after one confirmation.
3. Make a local Chromium available on `PATH` or set
   `runtime.engine.chromium` to its absolute path.
4. Run `:checkhealth strdl` and clear any WARN lines before using the runtime.

### 3.1 Add the plugin

lazy.nvim:

```lua
{
  'PedroZappa/strdl-nvim',
  -- ftdetect must run before FileType; do not lazy-load on FileType alone.
  lazy = false,
  -- Installs the optional helper dependencies on install and update.
  build = 'npm ci --prefix runtime-helper',
  opts = { config_version = 1 },
}
```

packer.nvim:

```lua
use({
  'PedroZappa/strdl-nvim',
  run = 'npm ci --prefix runtime-helper',
  config = function()
    require('strdl').setup({ config_version = 1 })
  end,
})
```

Manual installation: clone the repository into a directory on `runtimepath`
and call `require('strdl').setup({ config_version = 1 })` once during startup.

### 3.2 Install the language server

Either install it globally:

```sh
npm install --global strudel-lsp-server@1.9.4
```

Or run the opt-in bootstrap command inside Neovim:

```vim
:StrdlBootstrap
```

`:StrdlBootstrap` asks for confirmation once and installs whatever is missing:
the pinned server into `stdpath('data')/strdl/npm` without changing global npm,
the pinned Tree-sitter parser, and the hidden-runtime helper dependencies into
`<plugin>/runtime-helper` (skipped with a warning when the plugin directory is
read-only). Nothing is downloaded, installed, or built during `setup()`. From a
shell the equivalent is `make bootstrap` (which assumes yes).

### 3.3 Parser

An existing ABI 15 `strudel` parser on `runtimepath` is detected automatically.
To have the plugin build the pinned `3.0.2` parser, either set
`parser.auto_install = true` or call `require('strdl.ts').install()` (shell
equivalent: `make parser-install`). Building needs `npm`, `tar`, and the
`tree-sitter` CLI `>= 0.25`; it is never done implicitly.

### 3.4 Runtime helper and bundled Strudel assets

The runtime is optional, but **audio, `:StrdlGo` and inline visuals do not work
until the helper dependency is installed**. `:StrdlBootstrap` (3.2) installs it
alongside the LSP and parser. If you only need helper dependencies — for
example with a global LSP or an existing parser — run once:

```vim
:StrdlInstallRuntime
```

It asks for confirmation, runs `npm ci --prefix runtime-helper` in the plugin
directory, verifies `playwright-core`, and reports the result. Nothing is
installed during `setup()` or from the test gate (ADR-0056). If the lazy.nvim or
packer `build` / `run` recipe from 3.1 is present, this already happened on
install or update and you can skip the command.

In a source checkout the shell equivalents are:

```sh
npm ci --prefix runtime-helper
make vendor-strudel
```

`make helper-refresh` runs both steps again after changing pinned versions.
The helper dependency is needed **only for audio and inline visuals**:
editing, Tree-sitter, LSP, the sidebar and the offline reference work without
it. A local Chromium on `PATH` (or an explicit `runtime.engine.chromium` path)
is also required for the hidden runtime; `:checkhealth strdl` reports what is
missing.
The helper serves a bundled page from an ephemeral loopback HTTP server, so no
public website or network fetch is needed at runtime. Exact helper and
`@strudel` versions are pinned in `runtime-helper/package-lock.json`;
Hydra assets are vendored locally as well.

### 3.5 Verify the installation

```vim
:checkhealth strdl
" :StrdlHealth is an alias
```

Health reports Neovim and ABI versions, parser/query status, Node/npm and
server versions, LSP attach state, helper and Chromium candidates, runtime
state, consent state, vim.ui.img availability and setup guidance, Telescope
availability, snippet
directories, project config validity, and plugin conflicts. After a successful
`:StrdlStart`, it also prints the entire negotiated `strdl/1` handshake:
helper version, protocol version, bundled `@strudel` package versions,
Chromium version, and capabilities.

Generate local help tags with `make docs-tags` (or `:helptags doc`) so `:help
strdl` and its sub-tags resolve.

---

## 4. Your first session

1. Open a `.strudel` or `.strdl` file. Filetype, Tree-sitter, and the LSP
   attach automatically; nothing starts audio yet.
2. Check `:checkhealth strdl` and resolve any missing server, parser, helper,
   or Chromium item.
3. Start the hidden runtime:

   ```vim
   :StrdlStart
   ```

   This creates and owns the helper and hidden Chromium and reaches `ready`
   **without sound**.

4. Grant audio explicitly when you are ready to hear output:

   ```vim
   :StrdlEnableAudio
   ```

   By default `runtime.engine.autoplay_gesture = false`, so no browser
   gesture is simulated. The alternative setting, `'prompt'`, asks through
   `vim.ui.select` on the first audio start. A grant lasts for the current
   session only and is never persisted.

5. Evaluate the buffer:

   ```vim
   :StrdlEval
   " or <leader>sE
   ```

   With no arguments, evaluation means the whole buffer (`scope = 'buffer'`).

   Shortcut: `:StrdlGo` does steps 3–5 and 7 in order — it enables inline
   visuals, starts the runtime, grants audio for this session, and evaluates
   the whole buffer. A failed stage stops the chain and is reported once.
6. Stop safely:

   ```vim
   :StrdlStop          " stop the scheduler
   :StrdlPanic         " cancel pending/auto eval, then mute, stop, and hush
   ```

7. Optionally see visuals: enable inline frames with `:StrdlVisual on`
   (`:StrdlVisual` toggles, `:StrdlVisual off` disables) and evaluate code with
   a graphics call, for example `note("c4 e4")._pianoroll()`. Evaluation is
   audio-only while visuals are off. With `vim.ui.img` configured, the real
   canvas frame appears inline under the evaluated line. If it cannot render,
   one notice is shown and no visual is drawn; audio is unaffected.
   `:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` are
   retired no-ops that only print guidance.

8. When finished:

   ```vim
   :StrdlQuit
   ```

   This stops playback, clears inline image placements, and kills only
   processes the plugin owns. `VimLeavePre` performs the same cleanup
   automatically.

Open `:StrdlTutorial` any time for the built-in command and shortcut
cheatsheet, which covers every `:Strdl` command, the default `<leader>s*`
mappings and the opt-in `ic` /`ac` text objects. Sidebar keys are not duplicated
there; `?` in the sidebar shows the full sidebar key list. The one-command
`:StrdlGo` first
set is mapped to `<leader>sg`. The sidebar's
Tutorial row opens the same cheatsheet in a float. Both `:StrdlTutorial` and
bare `:Strdl` now open with a compact first-set checklist (provisioning,
`:checkhealth strdl`, `:StrdlGo`, and the Neovim 0.13+ Kitty visual
prerequisite). Run bare `:Strdl` for a dashboard of the current session,
consent, and visual state. The dashboard
color-codes headings, field labels, commands, and status
values (`StrdlDashboard*` highlight groups), which link to core Neovim groups
so they follow your colorscheme; override any group to customize it.

---

## 5. Editing: filetype, Tree-sitter, and LSP

### 5.1 Filetype and Tree-sitter

`.strudel` and `.strdl` files both get filetype `strudel`. Tree-sitter starts
with the ABI 15 `strudel` grammar. Folding uses `vim.treesitter.foldexpr`, and
incremental selection (`an`, `in`, `[n`, `]n`) can grow an eval target. The
default `commentstring` is `//`.

Parser `3.0.2` closes the former `%`, `&&`, `||`, `??`, `?.`, and non-ASCII JS
identifier gaps. Remaining grammar gaps that Acorn/krill accept: object
shorthand, object destructuring, rest parameters and spread arguments, default
imports, regex literals, and mini-notation shorthands such as `c!` / `c!!` and
`c(3, -8)`. Evaluation tolerates these remaining gaps while refusing
structurally unsafe code (`runtime.safety.require_parse_ok = true`); the refusal
is a structured log entry, not a crash. Set that option to `false` only
deliberately.

`strudel-lsp-server@1.9.4` depends on `tree-sitter-strudel@3.0.2` and
`strudel-formatter@0.3.1`, closing the former `%`, `??`, `&&`, `||`, `?.` and
non-ASCII identifier parser gaps on both sides. The catalog can still emit
informational `unknown-global` / `unknown-pattern-method` hints for valid local
names such as editor-owned markers like `_animate`. These come from the
published server's generated facts, not from this plugin. Server ADR-188
resolved `setcps` and ADR-201 resolved the Kabelsalat `S` helper; only
`_animate` remains an editor-owned exception (server ADR-202). Curated
defaults still downgrade those two codes to `hint` for other runtime-injected
names (operator decision in archived R-144), overridable via
`lsp.settings.strudelLsp.diagnostics.severity`, including `off`. All
`syntax-error` diagnostics pass through unchanged, including genuine errors on
formerly gapped tokens; see ADR-0084 for the parser upgrade and ADR-0085 for
the LSP upgrade.

Tree-sitter is syntax-only. The `@local.reference` capture is a blanket
syntactic capture and must never be used for rename or definition — use the LSP.

### 5.2 LSP features and mappings

The plugin registers the built-in config `strudel_lsp` and attaches it to
`strudel` buffers. Roots are resolved from `lsp.root_markers` (by default
`package.json` and `.git`). Mappings are buffer-local and created only when
`client:supports_method()` reports support.

Published v1 supports incremental sync, completion, hover, signature help,
definition, references, document highlight, call hierarchy, document and
workspace symbols, rename (with prepare), formatting and range formatting,
folding, selection ranges, inlay hints (off by default), semantic tokens, and
code actions (`quickfix`, `refactor.inline`, `refactor.extract`).

The plugin does **not** depend on declaration, type definition, implementation,
document links, colors, code lens, linked editing, inline values, on-type
formatting, monikers, or pull diagnostics from the server. Pull diagnostics and
semantic-token range/delta are published additively by the server since `1.1.0`
and negotiated only on client request, but this plugin does not request them.
Completion uses Neovim's built-in omnifunc (`<C-x><C-o>`); `<C-s>` invokes
signature help. The
published server advertises only `.` as a completion trigger character, so
built-in autocompletion opens after a dot (for example `note("bd").`). With
`lsp.completion.identifier_trigger = true` (the default), a throttled
`TextChangedI` trigger also invokes the built-in omnifunc on bare identifier
prefixes of two or more characters outside strings and comments, so typing `not`
offers `note` without any extra plugin. Set `identifier_trigger = false` for
dot-only and manual completion. No `nvim-cmp` /`blink` engine is bundled; health
detects those plugins as possible conflicts, and you may install one in your own
config if you prefer fuzzy matching and snippet expansion. Inside `{ ... }`,
`lsp.completion.widget_options = true` (default) offers up to seven documented
option keys with comma-triggered remaining keys; only calls with real option
objects (visual widgets, `initHydra`, `lfo`, `env`, `print`) participate. Hydra
generators such as `osc`, `shape` and `voronoi` take positional arguments in
`hydra-synth@1.4.0`, so they show named parameters in signature help
(`osc(frequency, sync, offset)`) instead of `{ key: value }` keys.
Conventional LSP bindings are used where possible. The plugin adds buffer-local,
capability-gated mappings for `K` (hover) and `gd` (definition). Neovim 0.11+
already provides `grr` (references), `grn` (rename), `gra` (code action), `gO`
(document symbols), and `<C-s>` in insert mode (signature help); the plugin does
not override them, and it never maps bare `gr`.

Capability-gated leader aliases added by the plugin:

| Mapping | Action |
| --- | --- |
| `<leader>sh` | Hover |
| `<leader>si` | Signature help |
| `<leader>sr` | Rename |
| `<leader>sc` | Code action |
| `<leader>sy` / `<leader>sY` | Document / workspace symbols |
| `<leader>sx` | Document highlight |
| `<leader>sF` | Format buffer |
| `<leader>sci` / `<leader>sco` | Incoming / outgoing calls |

`gd` (definition) resolves symbols that have a declaration in a workspace file
or an import. Built-in functions such as `note` and runtime-injected names have
no workspace declaration, so `gd` returns nothing for them — that is a server
limitation, not a failed mapping. The server still offers completion, hover and
signature help for representative runtime/Hydra names: `initHydra`,
`clearHydra`, `H`, `o0` –`o3`, `setCps`, `s_polymeter`, `_scope` and
`_spectrum`.
The offline reference carries the same facts when the LSP client is absent;
enable the optional `editor.providers.reference` provider or use
`:StrdlReference`. To read the Hydra implementation, open the vendored helper
assets directly:
`runtime-helper/public/vendor/@strudel/hydra/dist/index.mjs` and
`runtime-helper/public/vendor/hydra-synth/dist/hydra-synth.js`; the import map
is in `runtime-helper/public/index.html`.

`:StrdlRestartLsp` re-registers and re-enables the config without changing the
server contract.

### 5.3 Diagnostics

The server is intentionally conservative: no cascading syntax errors and no
semantic conclusions while syntax is invalid. Configurable codes and their
defaults are `syntax-error` (warning), `unknown-global` (information),
`unknown-pattern-method` (information), `empty-group`, `unmatched-close`,
`mismatched-close`, and `empty-step` (all warning). Severities may be `error`,
`warning`, `information`, `hint`, or `off`; `off` also suppresses the derived
quick fix, which exists only for the four mini-notation structural codes.

`diagnostics.update_in_insert` defaults to `false`, and virtual text is
limited to the current line. `:StrdlDiagnostics mute|unmute|toggle` (and
`<leader>sd`) changes only the display namespace; it does not stop the server
or change its configuration. Diagnostics never block evaluation.

---

## 6. Evaluating code

### 6.1 Scopes

| Scope | Meaning |
| --- | --- |
| `buffer` | Whole document; the canonical Strudel path (default for no-argument eval) |
| `node` | Smallest meaningful Tree-sitter ancestor |
| `line` | Current line |
| `selection` | Current visual selection |
| `auto` | Visual selection, otherwise node, otherwise line |
| `mini` | One mini-notation step/subsequence/euclidean node |

```vim
:StrdlEval              " whole buffer
:StrdlEval buffer 12    " whole buffer 12
:StrdlEval selection    " current visual selection
:StrdlEval mini         " first mini node in the buffer
```

```lua
require('strdl').eval()                             -- buffer, current buffer
require('strdl').eval({ scope = 'line' })           -- current line
require('strdl').eval({ scope = 'auto', bufnr = 12 }) -- explicit buffer
-- Select the second mini step without changing the buffer text:
require('strdl').eval({
  scope = 'mini', mini = { kind = 'step', index = 2 },
})
```

`mini` uses the pinned Tree-sitter grammar; `kind` accepts `step`,
`subsequence`, `euclidean` or `any`, and `index` is one-based. It refuses
malformed selectors (`mini_invalid`) and absent nodes (`mini_unavailable`)
rather than evaluating a line. `<leader>se` uses `auto`; `<leader>sE` uses
`buffer`. In Visual mode,
`<leader>se` evaluates the selection.

### 6.2 Buffer vs. fragment

Strudel's own editor evaluates the whole document, so `buffer` is the safe
default and uses `should_hush = true`: it replaces current patterns and clears
named `$:` patterns. Fragments (`node`, `line`, `selection`, `auto`) use
`should_hush = false` so named patterns are not wiped. With
`runtime.eval.fragment_context = 'definitions'`, top-level `const` /`let`/
`function` and `import` declarations are prepended to the fragment so
identifiers resolve. If composing a fragment is unsafe, evaluation falls back
to whole-buffer evaluation with a non-modal warning. Buffers containing `$:`
or `$name:` labels are passed through to Strudel unchanged; the helper only
stacks unlabelled standalone expressions, since a label inside `stack(...)` is
invalid JavaScript. The hidden page also imports `@strudel/repl` before
`@strudel/web`, so evaluation uses the Pattern class whose `.p` method Strudel
injects; `$:` labels therefore do not fail with `s(...).p is not a function`.

Evaluation never mutates your buffer. Every eval is checked for parse errors
and `runtime.safety.max_code_bytes` (65,536 by default) unless explicitly
overridden.

### 6.3 In-flight policy, history, and auto-eval

- At most one evaluation is in flight. `runtime.eval.in_flight = 'latest'`
  means newer queued work supersedes older work; evals never run concurrently.
- `:StrdlHistory` opens a bounded history (200 entries by default). Code is
  hidden from history unless `debug.include_code = true`.
- Auto-eval is off by default (`:StrdlToggleAutoEval` or `<leader>sa`). Its
  default mode, `refresh_only`, may refresh an already-running set but will
  **not** start one; a skipped start produces a non-modal notice and a
  structured log. Auto-eval is cancelled on `BufLeave`, `FocusLost`, `stop`,
  `panic`, `quit`, `disconnect`, and eval error.
- Save-triggered eval is separate and on by default (`runtime.eval.on_save =
  true`); run `:StrdlToggleSaveEval` to disable or re-enable it. After saving a
  Strudel file it evaluates the whole buffer with manual semantics, so an
  already-granted `:StrdlEnableAudio` consent lets playback update on save.
  Without consent it
  refreshes visuals only; it never simulates an audio gesture. Before the save
  eval runs, visuals are reset the same way re-sending `:StrdlGo` does, so
  stale inline frames, backgrounds, sliders and source marks are cleared. When
  the save eval settles, the sidebar is refreshed the same way pressing `R`
  there is.
- `:StrdlTempo {bpm}` sets the tempo. `<leader>st` only prefills the command
  line from a `bpm = ...` or `setcpm(...)` value found in the buffer; it does
  not evaluate or run the command for you.
- Eval marks temporarily highlight the evaluated range
  (`ui.eval_marks`, `ui.eval_mark_ttl_ms = 1500`).

Every accepted or refused eval emits `StrdlEvalPre` and `StrdlEvalPost` user
autocommands with versioned payloads (see
[Autocommands and events](#autocommands-and-events)).

---

## 7. Runtime, sessions, and consent

### 7.1 Session lifecycle

The default session is named `default` (`runtime.default_session`).

| Command | Effect |
| --- | --- |
| `:StrdlStart` | Create and own the helper + hidden Chromium; reach `ready` without audio |
| `:StrdlConnect` | Attach the transport to a running helper or custom provider; launches and owns one if none exists |
| `:StrdlDisconnect` | Detach the transport; **does not** kill the helper |
| `:StrdlQuit` | Stop, close visuals, and kill only processes the plugin owns |

The internal state machine runs `absent → starting → handshake → ready →
evaluating → ready`, with `connecting` used during reconnect and `error` /
`disconnected` transitions available. `:StrdlStart` does not produce sound by
itself.

With `runtime.reconnect = true`, an **unexpected** helper exit triggers bounded
internal exponential backoff: each retry starts a fresh helper, repeats the
`strdl/1` handshake, and reattaches the engine. There is no separate delay or
attempt-count config key. Explicit disconnect, quit, and `VimLeavePre` cleanup
never retry. After an intentional disconnect the helper keeps its engine, and
the next `:StrdlConnect` reattaches it instead of launching another browser.

`strdl.session.list()`, `strdl.session.get(name)`, `strdl.session.start(name)`,
and `strdl.session.quit(name)` expose named sessions; `strdl.sessions()` remains
an experimental listing. Local session state is saved only through the explicit
`strdl.session.save(name, state)` API, and `session.persist = true` is required
to permit writes. Nothing is restored automatically at startup, no grant is
persisted, and no browser profile state is stored. `strdl.session.load(name)`
reads a previously saved state when asked. Named sessions own an isolated
hidden Chromium and audio context; there is no shared clock or phase-locked
playback between sessions (R-122 confirmed 2026-12-22, ADR-0037 is a design
record only).

### 7.2 Playback controls

| Command | Effect |
| --- | --- |
| `:StrdlStop` | Stop the scheduler |
| `:StrdlPause` | Pause, preserving phase where the runtime supports it |
| `:StrdlHush` | Clear named patterns and transforms |
| `:StrdlPanic` | Cancel queued/auto eval, then mute + stop + hush |
| `:StrdlMute` | Toggle mute |
| `:StrdlTempo {bpm}` | Set tempo in BPM |

Stop, pause, and hush are applied ahead of default-priority controls and
cancel pending evaluation; panic is a single highest-priority barrier. Engine
work already in flight cannot be force-aborted, but its result and errors are
suppressed and the helper returns to `ready`.

### 7.3 Audio consent

Browser autoplay policy requires a user gesture. `strdl.nvim` never fabricates
one silently.

- `runtime.engine.autoplay_gesture = false` (default): never simulate a
  gesture. Use `:StrdlEnableAudio` / `strdl.grant_autoplay()` when you want
  sound.
- `'prompt'`: ask through `vim.ui.select` on the first audio start of a
  session. This may ask, but never auto-grants.
- Consent is per session and is never persisted. The helper enforces the gate
  independently: autostarting evaluation fails with
  `autoplay_consent_required` until consent is granted. `connect` never checks
  consent or performs a gesture.
- Enumerating hidden Chromium audio output devices via upstream
  `web.getAudioDevices()` requires `getUserMedia({ audio: true })` (microphone
  permission). It is **opt-in and separate from audio playback consent**:
  `:StrdlEnableAudioCapture` / `strdl.grant_audio_capture()` grant
  per-session capture consent, then `strdl.audio_devices()` returns up to 32
  bounded `{ label, id }` entries. Without the grant, `audio.devices` fails
  with `audio_capture_consent_required`; the OS-based sidebar device picker
  remains available without microphone access (R-130).
- Health reports `not granted`, `prompt configured`, or `granted`.

The `<leader>ss` and `<leader>sl` mappings request consent only as a direct
keypress after `:StrdlStart` reaches ready; they do not fabricate a gesture.
`:StrdlEnableAudio` remains available for explicit use.

---

## 8. Visuals inside Neovim

Visuals are image-only and inline under
[ADR-0041](adr/0041-image-only-inline-visuals.md), with one opt-in exception:
[ADR-0060](adr/0060-hydra-background-presentation.md) adds a window-sized
Hydra background behind text. There are no `strdl://visual/*` windows, no
`strdl-visual` buffers, no layouts, no draw/native source pickers, and no ASCII
or native text renderer.

### 8.1 How an inline image appears

1. Evaluate a `.strudel` buffer containing a graphics call such as
   `note("c4 e4")._pianoroll()`.
2. The plugin detects `_pianoroll`, `_punchcard`, `_spiral`, `_scope`,
   `_pitchwheel`, `_spectrum`, and the plugin-specific `_animate` in the code
   and records the source row from the latest `StrdlEvalPre` anchor.
3. The hidden page calls the pinned `@strudel/draw` painters on a real
   offscreen 2D canvas and emits `visual_image` with a bounded local PNG path,
   `widget_type`, optional `seq`, `width`, `height`, and `source = 'canvas'`.
   No pixel bytes or remote URLs cross the `strdl/1` protocol.
4. `vim.ui.img` places the PNG below the evaluated source line. Matching
   virtual rows are reserved under that line, so another graphics call on a
   later line gets its own space instead of being covered. When several
   graphics calls share a source line, a display-only virtual line break
   precedes each later call and its frame renders below that virtual call line.
   The concealed source tail is restored when the frames clear; the composition
   buffer text is never modified and no window is opened.

`editor.runtime_visual` is the image-only inline switch. `visual.image.fps`
and `visual.image.max_frame_bytes` bound capture and transport cost.

```vim
:StrdlEval                     " evaluate the whole buffer
" or <leader>sE / <leader>se for a fragment
```

### 8.2 Backend and failure behavior

Underscoreless Strudel REPL visual methods (`pianoroll()`, `punchcard()`,
`wordfall()`, `spiral()`, `pitchwheel()`, `scope()` /`tscope()`, `fscope()`,
`spectrum()`, `animate()`, plus global `pianoroll(expr)` / `pitchwheel(expr)`)
render as full-window `vim.ui.img` backgrounds with a negative z-index when
`:StrdlVisual on` is active (ADR-0068). They are stripped from the code sent to
Strudel (they return `this` upstream, so composition is preserved) and painted
on a bounded hidden 960×540 canvas driven by the helper poll; upstream's own
`#test-canvas` /rAF loops are never started. Underscore-prefixed calls stay
inline under the code line. Teardown on stop, pause, hush, disconnect and quit
clears both hidden canvases and Neovim placements. Known deviations:
`spectrum()` uses the pinned upstream scrolling waterfall
(`speed`/`min`/`max`/`color`), and `scope()` /`fscope()` use the bounded
64-sample analyser. `visual.background` (ADR-0080) adds a translucent dark
scrim at `zindex = -1` above background visuals and a saved/restored
high-contrast `winhighlight` profile for readability; both default on and
clean up with the visual placement.

`visual.inline.image_backend` accepts only `'vim.ui.img'` (default) or `false`.
There is no backend detection chain: no external image plugin, `ueberzugpp`,
ANSI, or ASCII renderer is used. `vim.ui.img` is built into Neovim 0.13+ and
requires a Kitty-protocol terminal; use `:checkhealth vim.health` to confirm
terminal support. Inside tmux, tmux consumes Neovim's bare Kitty APC sequences,
so `set -g allow-passthrough on` must be configured; the renderer then wraps its
own image sends in tmux DCS passthrough and adds the pane's `#{pane_left}` /
`#{pane_top}` offset so placements land inside the Neovim pane. Neovim's own
support probe cannot see through tmux, so `make real-native-img` validates the
wrapped path there instead. If a stale image from an earlier session remains in
the outer terminal, restart the tmux pane or run
`:lua vim.ui.img.del(math.huge)`
once; the latter also clears images belonging to other programs.

Kitty placements belong to the outer terminal, so on Neovim `FocusLost` (for
example switching tmux windows or panes) the renderer deletes all placements
while keeping the cached frames, and restores them on `FocusGained`. Enable
tmux `focus-events` (`set -g focus-events on`) so those events arrive; the
hidden engine also pauses visual streams while hidden (`pause_when_hidden =
true`). This applies to both inline and full-window/Hydra images.

If Neovim is older than 0.13, the terminal is unsupported, visuals are disabled,
or a render fails, the plugin shows one non-modal notice per session and draws
zero visuals. Audio evaluation is unaffected, and there is no text fallback.

Hydra may still run in the hidden engine when WebGL is available. An opt-in
`hydra` source can render its real frames inline or across the whole window
behind the text; see ADR-0060. The inline presentation remains the default.

Upstream init-hook parity is opt-in (ADR-0072): set
`runtime.engine.feed_strudel = true` to feed Strudel's draw canvas into Hydra,
and `runtime.engine.soundfonts = { enable = true, dir = '/path/to/sound' }` to
serve your own legally obtained upstream soundfont `.js` files over loopback
(no CDN fetch; this plugin vendors no soundfont assets). Grant hidden audio
capture with `:StrdlEnableAudioCapture` before calling `strdl.audio_devices()`
for Chromium's device list.

Live slider controls (`visual.slider.enable = true` by default, ADR-0070)
render a virtual-text bar on lines containing `slider(value, min, max, step)`
without editing the buffer. With the cursor on that line, `<Left>` / `<Right>`
adjust by one step and `<C-Left>` / `<C-Right>` by ten steps; the new value is
sent through `slider.set` and read by the hidden engine at query time, so a
playing set changes immediately without re-evaluation. Use `:StrdlSlider` to
toggle the controls.

R-134 refinements (ADR-0075): extmarks refresh on `TextChanged`,
`TextChangedI` and `FileType` for `strudel` buffers, so editing a slider call
updates or clears its bar without re-evaluation. When multiple sliders share
one line, `<Left>` / `<Right>` pick the slider nearest the cursor column,
breaking ties to the leftmost call, and each visual bar is prefixed with its
effect method (such as `lpf` or `gain`) so the bars are easy to tell apart
(ADR-0090). `visual.slider.mouse = true` by default enables
`<LeftMouse>` / `<LeftDrag>` / `<LeftRelease>` dragging (column mapped across
10 cells to `[min, max]`, quantized to `step`, aligned with the rendered
`●` dot cell); set it to `false` to opt out (ADR-0088, ADR-0091). Mouse
events outside a slider pass through to normal editing, buffer text is never
modified, and `slider.set` validation is unchanged.

In an active mixer, bus chain and send-stem bars take a dedicated theme-linked
highlight (`StrdlSlider<Effect>`, such as `StrdlSliderDub` or
`StrdlSliderSpace`), so each effect bus added with `:StrdlMixerBus` is
recognisable at a glance (ADR-0096). Distortion and modulation buses (`acid`,
`lofi`, `pulse`, `tape`) share the purple `Statement` link, while dry-stem
`.gain(...)` bars use `StrdlSliderWarm` (ADR-0097). Sliders outside a mixer keep
`StrdlSlider`; override any group with `:highlight StrdlSliderDub guifg=...`.

### 8.3 Visual commands and status

- `:StrdlVisual on|off|toggle` enables, disables, or toggles inline image
  frames. Evaluation is audio-only while visuals are off; disabling also clears
  active images. `strdl.set_visual(bool)` and `strdl.toggle_visual()` drive the
  same facade.
- `:StrdlVisual hydra` starts the opt-in inline Hydra source.
  `:StrdlVisual hydra background` places a window-sized Hydra frame behind the
  text using a negative z-index; it is off by default, needs a Kitty-protocol
  terminal and reports a non-modal error when placement is rejected. No window
  or text fallback is created. `strdl.set_visual_source({ source = 'hydra',
  presentation = 'background' })` is the API form.
- `:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` are
  retired compatibility no-ops that print guidance; they open nothing, write
  no PNG, and produce no text summary.
- `strdl.visual.show/stop/summary/snapshot/visibility` are retired the same way.
- `strdl.visual.status()` reports `{ enable, backend, session, source,
  presentation, image }`.
- Inline images are cleared on stop, disconnect, `:StrdlQuit`, and
  `VimLeavePre`.
- `:StrdlExportPng [path]` remains a separate explicit export under
  `runtime.io.export.png`; it is not a visual snapshot. For Hydra, pass
  `{ source = 'hydra', window = 'strdl://visual/hydra' }` through
  `strdl.export_png()`; the helper writes the latest captured frame only after
  the export gate is enabled.

To check interactively from a checkout, run `make visual-session` (an opt-in
image-only session, not part of `make verify`). The opt-in
`make real-engine-inline` renders real canvas PNG frames including `_animate`.
`make real-pianoroll-matrix` renders 42 systematic `_pianoroll()` settings cases
and asserts that visible settings change the PNG. Source options such as
`cycles`, `playhead`, `overscan`, `fold`, `labels`, `vertical`, `flipTime`,
`flipValues`, colours and `hideNegative` reach the captured frame; the hidden
page also applies the upstream wrapper's query window and negative-onset filter
that the raw painter skips. The `id` option remains a no-op because each widget
already uses its own captured pattern. `smear > 0` retains a persistent canvas
per widget key and suppresses the painter's per-frame clear, so traces
accumulate across frames of one evaluation and reset on the next evaluation.
Running the LSP formatter is safe: a graphics call split across several lines is
still treated as one statement, so options such as `vertical` and `labels` reach
the captured frame and evaluation no longer fails with `Unexpected token`.
`_punchcard()` now drops the REPL tag option before creating its painter, so an
`id` in the call no longer filters out every note; `cycles` and `playhead` are
documented no-ops because the pinned upstream `getPunchcardPainter` derives both
from the supplied `[-2, 2]` timeframe and overrides any user values, so our
capture matches the web REPL exactly. `make real-punchcard-matrix` renders 28
systematic settings cases and `make punchcard-parity` is a progressive human
walk; see
[`PUNCHCARD_PARITY_MANUAL.md`](PUNCHCARD_PARITY_MANUAL.md).
`_scope()` now draws a real waveform from the analyser signal. Without an audio
grant it draws a flat baseline; with `:StrdlEnableAudio` it follows the sound.
`color`, `thickness`, `scale`, `pos`, `trigger` and `align` reach the frame, and
each call gets a numeric analyser id for its occurrence, so two scopes in one
buffer do not share a signal. An explicit `id` in the call is respected instead.
`make real-scope-matrix` renders 13 systematic settings cases and
`make real-scope-waveform` checks two live scopes with audio consent;
`make scope-parity` is a progressive human walk from baseline to stress; see
[`SCOPE_PARITY_MANUAL.md`](SCOPE_PARITY_MANUAL.md).
`_spectrum()` now renders the pinned upstream scrolling waterfall: each frame
shifts the previous canvas left by `speed` pixels and paints one logarithmic
frequency column at the right edge using `min` /`max` dB bounds and `color`
(R-131, ADR-0073). Without an audio grant it draws a flat baseline; with
`:StrdlEnableAudio` it follows the sound. Invalid or out-of-range values fall
back to the documented defaults instead of hiding the column. Each call gets
its own analyser id and a persistent canvas key, so two spectra in one buffer
do not share a signal or history; an explicit `id` in the call is respected.
`thickness` only sets `ctx.lineWidth` and `smear` is ignored by upstream's
`Kx`, so both remain exact upstream no-ops for `_spectrum`; in a composite
full-window background, spectrum layers use a fresh canvas per frame and show
only the current column. The silent baseline uses the configured colour and
`pos` (white at 0.75 by default). `make real-spectrum-matrix` prints
`PASS: 15 spectrum settings cases rendered` with baseline hash
`a9568a21ec58` (identical for silent `min` /`max`, `scale`, `lean`, `thickness`,
`speed`, `smear` and invalid values, while `pos` and colour cases differ).
`make real-spectrum-bars` verified 36 unique live frames per widget, and
`make real-spectrum-waterfall` prints
`PASS: waterfall options diverge on identical signal` with 30 unique frames
per key, confirming `speed` and dB-window differences against one shared
synth signal. For progressive human walks, use
`make spectrum-waterfall-wizard` (current waterfall contract, see
[`SPECTRUM_WATERFALL_MANUAL.md`](SPECTRUM_WATERFALL_MANUAL.md)) or the older
`make spectrum-parity`; see
[`SPECTRUM_PARITY_MANUAL.md`](SPECTRUM_PARITY_MANUAL.md).
`_spiral()` now forwards its documented options to the pinned painter. `size`
sets the canvas dimension (275 by default) and the painter receives `size / 5`;
`stretch`, `inset`, `thickness`, `cap`, `padding`, `steady`, `fade`,
`activeColor`, `inactiveColor`, `colorizeInactive`, `playheadLength`,
`playheadThickness` and `playheadColor` are bounded and forwarded. Invalid or
out-of-range numeric values fall back to the pinned defaults rather than
producing degenerate geometry. `steady` changes the rotation from the live
clock, so it has no visible effect on a refresh-only snapshot (a real
limitation of static frames, not a dropped option); the playhead
sits outside the canvas at the default `inset: 3`, so a smaller inset is needed
to see playhead colour and thickness. The REPL's `id` tag filter is dropped
because each call already has its own captured pattern. On 2026-12-12
`make real-spiral-matrix` printed `PASS: 18 spiral settings cases rendered`,
with option-driven PNG differences for geometry, colours and combined settings
and an identical frame for `steady`; `make spiral-parity` is a progressive
human walk; see [`SPIRAL_PARITY_MANUAL.md`](SPIRAL_PARITY_MANUAL.md). For a
progressive human walk
that escalates from one frame to stress, use `make pianoroll-parity`; see
[`PIANOROLL_PARITY_MANUAL.md`](PIANOROLL_PARITY_MANUAL.md). For an exhaustive
human check of every 1–5 widget combination, use `make visual-matrix`; see
[`VISUAL_MATRIX.md`](VISUAL_MATRIX.md).

Upstream `print()` and `_print()` (R-132, ADR-0074) are routed to bounded
`:StrdlLogs` entries with `data.code = 'strdl_print'`; `_print` also carries a
bounded `widget_key`. No inline text widget, managed window or canvas is
created. `markcss` and the website-only console drawer / preset browser remain
excluded (`markcss` injects arbitrary CodeMirror CSS with no portable Neovim
extmark mapping). Upstream's 250 ms logger deduplication may collapse identical
lines emitted in quick succession.

`:StrdlConsole` (`strdl.console()`) toggles an anchored bottom-right float that
streams those bounded runtime log entries live, newest at the bottom, with
severity-highlighted prefixes (ADR-0101). Like the arrange section HUD
(ADR-0088), it is non-focusable, mouse-transparent and follows the code
buffer across sidebar toggles, splits and resizes. Opening it reads the active
session's log ring buffer; every `StrdlLog` event refreshes the float while it
is open, and `VimLeavePre` closes it.

### 8.4 Current-note highlight

With visuals enabled, the background of the mini-notation token that is
sounding is filled in the source buffer. The fill uses the note's `color` when
the pattern supplies one, with black or white text chosen for readability;
otherwise it uses the neutral `StrdlVisualSource` group.
This is an editor decoration, not a visual widget: it never changes buffer text
or opens a window, and it works without the Editor Engine. Only active haps are
highlighted, using the helper's exact per-token source ranges, so a whole
`note("...")` string is not lit at once. Sustained notes stay highlighted after
their onset. Plain mini-notation patterns are highlighted too: the helper's
native event stream starts on every evaluation, not only when the pattern has a
graphics widget, because that stream carries the per-token source ranges. The
piano-roll canvas also leaves the sounding note outlined, matching the REPL
painter defaults.

`visual.source_highlight.enable` defaults to `true` but only applies while
visuals are on; `visual.source_highlight.highlight` and `max_entries` tune the
group name and the decoration cap. `:StrdlVisual off` clears the highlight, and
stop, disconnect, and `:q` clean it up. The filled background replaces the
earlier underline+bold approximation; exact hex colours need a true-colour
terminal, and you can override `StrdlVisualSource` or the generated per-colour
groups to restore the old look. When the buffer has an `arrange(...)` timeline,
the playing `[cycles, section]` line is also filled with the distinct
`StrdlVisualArrange` group on the section name, so you can see which section
of the song is live. `visual.source_highlight.arrange_announce` defaults to
`'both'`: a compact hover-info float at the upper-right of the code buffer
showing the live section and cycle progress, plus a non-modal notice on
forward section changes (ADR-0088). The float is non-focusable and
mouse-transparent, and stays the same distance from the code buffer's right
edge whether the sidebar is open or closed. Notices are suppressed on the
first observed section, on loop wrap-around and on seeks/jumps, are
rate-limited to one per 500 ms, and use `replace = true` so notification
plugins do not stack them; set `'float'`, `'notify'` or `'off'` to choose a
quieter mode (`'virt_text'` is accepted as a legacy alias for `'float'`). The
active section is always exposed as `vim.b.strdl_arrange_section` for
statuslines.
See
[ADR-0045](adr/0045-current-note-source-highlight.md) and
[ADR-0046](adr/0046-filled-source-highlight.md).

### 8.5 Accessibility

Canvas visuals rely on your terminal's image backend; there is no text
equivalent, highlight palette, glyph option, or focus layout for the canvas.
The current-note source decoration from §8.4 is a separate editor mark, not a
canvas fallback. Runtime, consent, and health state remain readable as text
through the statusline, `:StrdlInfo`, logs, and `:checkhealth strdl`. An
unusable image backend is reported once and never silently swapped for another
renderer.

---

## 9. Snippets, samples, and project workspaces

### 9.1 Snippets

A library of short patterns adapted from the official Strudel docs is shipped
with the plugin and appears in the picker by default. Each file has a `Source:`
comment pointing to its page. These are plugin data and need no trust grant;
set `snippets = { builtin = false }` to hide them.

The picker also includes the examples from the bundled offline Strudel
reference (`lua/strdl/data/reference.json`): every distinct example becomes a
virtual row with a stable `snippet:reference/<method>-<index>` id, the method's
description, category and tags, and prepared source lines. No files are written
and no trust grant is needed. Filters are literal and search names, metadata
and the example code, so `:StrdlSnippets gain` finds both a method named `gain`
and patterns that call it. The same `snippets.builtin = false` opt-out hides
these rows. See [ADR-0052](adr/0052-reference-examples-in-snippet-picker.md).

Additional snippets come from `snippets.dirs` plus directories registered with
`strdl.snippets.register_dirs(dirs)`. Only `.strudel` and `.strdl` files are
listed, sorted by path. Shipped entries have stable
`snippet:builtin/<relative-path>` ids; other entries use
`snippet:<workspace-relative-path>`. Optional metadata is read from
`// @strdl title: ...`, `// @strdl tags: ...`, and
`// @strdl description: ...` comments (`-- @strdl` is accepted as a
compatibility alias). Unreadable or malformed files produce non-fatal notices.
In a Strudel buffer, `:StrdlMetadata` or `<leader>sM` inserts or updates this
header in one undo step: the prompts are prefilled from existing values, an
empty `tags` or `description` is omitted, cancellation changes nothing, and no
code is evaluated.

To start a new composition before choosing a file name, `:StrdlNew` opens a
fresh unnamed, listed buffer with `filetype=strudel` in the current window and
sets the window-local working directory to the Strudel Vault (`:lcd`), so
`:w <name>.strdl` saves there by default. The vault path comes from
`workspace.vault_dir`, `STRUDEL_VAULT_PATH`, or
`~/C0D3/STRUDEL/strudel.vault`; if the directory is missing, a non-modal
warning is shown and the working directory stays unchanged. Scaffolding and
mixer commands work there immediately; the command refuses to abandon a
modified buffer and never evaluates or writes a file.

For a multi-section composition, `:StrdlScaffold` or `<leader>sC` inserts a
C major, 120 BPM template at the cursor in one undo step: `@strdl` metadata,
`SCALE` / `BPM` / `BEATS` constants with `setcpm(BPM/BEATS)`, four decoupled
mini-notation `introNotes` / `verseNotes` / `chorusNotes` / `outroNotes`
strings, four separate `introVoice` / `verseVoice` / `chorusVoice` /
`outroVoice` instrument bindings, four named section expressions, a
marker-delimited `studio` mixer (`// @strdl mixer: begin studio`... `end`)
with dry-compensated `introMix` / `verseMix` / `chorusMix` / `outroMix` strips
sending to one shared `studio` delay-and-hall bus (`s("bus").n(1)`, fixed
`roomsize(4)`), and one `arrange([cycles, sectionMix], ...)` timeline routed
through those strips. The mixer uses the same built-in `studio` preset as
`:StrdlMixer`: swap it with `:StrdlMixer warm`, add buses with
`:StrdlMixerBus`, or remove it with `:StrdlMixer off` (which restores bare
`arrange` section names). Mini-notation patterns are plain strings on their
own lines, so rewriting a motif never means editing inside `n(...)`,
`.scale(...)` or `stack(...)`. For another key or tempo,
`:StrdlScaffoldWizard` or `<leader>sW` uses Neovim prompts for starting style,
an instrument-preset count and picks, a section count and names, root note,
scale mode, motif style, BPM, beats per cycle (4 = 4/4), section cycle counts,
instruments and optional `drums`, `bass` and `synth` layers (each with its own
decoupled `*Notes` pattern); a confirmation prompt shows the choices before
inserting.

The setup wizard uses a built-in **fuzzy float picker** (no Telescope needed):
a query float fuzzy-filters the options while a side preview float shows the
generated source for the highlighted choice, including numeric prompts such as
BPM and section cycles. `<Up>` /`<Down>` or `<C-p>` /`<C-n>` move the selection,
`<CR>` confirms and `<Esc>` cancels; nothing stacks in the command line.

The wizard first offers **bundled starting styles** (`custom`, `minimal`,
`house`, `techno`, `breakbeat`, `ambient`, `jazz`, `cinematic`), then an
instrument-preset count, preset picks, a section count and names, and the
remaining choices. A bundle selects motif style, arrangement arc, density,
researched layer grooves, chord progression and tempo, then asks for the
preset and section details, root, mode, BPM and confirmation. The bundles
follow the official Strudel guides and the pinned
default voicing dictionary: house uses four-on-the-floor drums
(`bd*4, [- cp]*2, [- hh]*4`) with seventh-chord stabs; techno uses an
euclidean bass pulse (`0(3,8)`) and pedal harmony; breakbeat uses the
euclidean `bd(2,8), rim(3,8)` groove; ambient uses slow major-seventh
progressions; jazz uses a ii-V-I-vi turnaround (`^7`/`m7`/`7`) with a walking
bass; cinematic uses modal i-bVI-bIII-bVII harmony. The chosen style is
recorded in `@strdl tags`, so retune keeps using its harmonic formula.

`How many instrument presets?` (1-5) is followed by that many repeatable
`Instrument preset (n/N)` picks, with `Done` offered after the first pick to
stop early. Each preset maps the four section leads and the voiced optional
layers (`bass`, `counter`, `chords`) to allow-listed voices: `classic`
(sine/triangle/sawtooth), `warm` (triangle/sine), `bright` (square/sawtooth),
`brass` (`gm_tenor_sax`, `gm_trumpet`, `gm_acoustic_bass`,
`gm_electric_piano_1`) and `keys` (`gm_electric_piano_1`, `gm_trumpet`,
`gm_tenor_sax`, `gm_acoustic_bass`). Chosen presets supply lead voices for
successive sections (cycling when there are more sections than presets) and
merge layer voices in order so later picks win. GM voices are fetched on
demand by the pinned runtime soundfont catalogue and stay silent without
network access; the built-in superdough synths are fully offline. Bundled
styles offer only the five named presets; `custom` mode adds `custom` as a
sixth choice, which asks for each section's lead voice individually from the
four built-in synths. In addition to the five bundled anchors, the picker now
offers eighteen Wave 1 genre presets (`classical_orchestra`, `baroque_chamber`,
`romantic_salon`, `jazz_combo`, `big_band_swing`, `blues_jump`, `funk_soul`,
`disco_orchestral`, `gospel_organ_trio`, `rock_classic`, `folk_celtic`,
`bossa_nova`, `salsa_mambo`, `ambient_drone`, `cinematic_epic`,
`synthwave_electro`, `hiphop_lofi`, `reggae_dub`), all built from the 21
registered GM voices and the four offline synths.
`strdl.scaffold.instrument_presets()` exposes each preset's title, genre tags
and mechanically derived
`network_required` flag; only `classic`, `warm` and `bright` are offline.
`How many sections?` (1-8) then asks for one name per
section; blank input keeps the positional name (with a repeat id on later
cycles), and duplicate or reserved names re-prompt.

In `custom` mode it asks for **density** (`sketch` = lead only,
`duo` = lead + drums, `band` = lead + drums/bass/synth, `ensemble` = band plus
a slower `counter` melody, `custom` = explicit layer combination), root,
mode, motif style, **arrangement arc** (`flat` =
same layers everywhere, `build` = layers enter toward the chorus, `drop` =
layers strip in the outro, `breakdown` = drums-only verse and lead-only
outro), tempo, meter, section cycles, layer combination and a final harmony
prompt (`off` / `chords`). Choosing `custom` as an instrument preset stops
preset picks and asks for one lead-instrument voice per named section; named
presets skip those prompts. The `chords` layer uses
`chord(chordsNotes).voicing()` with a root/mode chord progression; all
layer motifs are editable `*Notes` strings on their own lines. Explicit
choices override bundle or density defaults.

After insertion, `:StrdlScaffoldRetune` or `<leader>sU` prompts for root,
mode, BPM and beats per cycle and updates `SCALE` / `BPM` / `BEATS` in place,
preserving hand-edited motifs, voices, layers and timeline in one undo step.
Key-derived `chordsNotes` follows the new key automatically; if you have
hand-edited the chords, retune asks `Keep` or `Update` before touching them.
Retune detects the `@strdl` header and constants rather than the full generated
grammar, so hand-written sections and extra declarations survive a retune.

For faster mid-set edits, `:StrdlScaffoldTempo {bpm}` rewrites only `const BPM`;
`:StrdlScaffoldLayer {drums|bass|synth|counter|chords|all} [on|off|toggle]`
(and `<leader>s1` ..`s5`) appends or removes a trailing `.gain(0)` on the layer
binding, leaving `stack(...)` references and motifs intact; and
`:StrdlScaffoldHarmony` cycles the chord progression formula and its `@strdl`
style tag. Each is one undo step, prompt-free, and never evaluates — follow
with `<leader>se` or `<leader>sE` to hear the change.

### Effect chains on the instrument under the cursor

`:StrdlEffect [chain] [static|sliders]` or `<leader>sp` applies a vetted
effect chain to the instrument under the cursor without evaluating or starting
a set, in one undo step. Cursor on a scaffold `*Notes` /`*Voice` constant, a
layer or section binding, a line inside `stack(...)`, or any Strudel pattern
expression works; the chain always lands on its **own reassignment line**
below a `let` declaration so long chains never crowd the instrument line:

```strudel
let intro = n(introNotes).scale(SCALE).sound(introVoice)
intro = intro.lpf(slider(1200, 200, 4000, 50)).gain(0.85)
```

Commenting out that single `intro = intro...` line turns the effect off without
changing `arrange(...)` or any other reference. An end-of-line `◀ <name>` tag
(with `*` for the slider variant) marks the effect line: it uses a bright
background while active and switches to the dimmed `StrdlEffectInactive`
background when the line is commented out (ADR-0092).

Calling `:StrdlEffect` with no argument opens a fuzzy float picker over the
library (`acid`, `dub`, `lofi`, `panned`, `pluck`, `pulse`, `space`, `studio`,
`tape`, `warm`) with a formatted preview showing the target and variant, the
resulting assignment with one chained call per line, and a table of slider
values, ranges and steps for slider variants (ADR-0089); `<Tab>` toggles
between the static and slider variants. `sliders` is the default; passing
`static` or `sliders` selects the variant explicitly, and `:StrdlEffect clear`
removes the active
chain.
Re-applying the same chain and variant removes the effect line; a different
chain swaps the single effect slot. The active effect is remembered by base
expression and variable name, so toggling still works after hand-editing a
slider value.

Slider variants embed `slider(value, min, max, step)` calls; short lines show
named extmark bars at end of line, while lines whose EOL bars would exceed 80
display columns place unnamed bars on one aligned virtual row below the
definition, each at its parent effect method name (ADR-0095).
`<Left>` /`<Right>` (or
`<C-Left>` /`<C-Right>` for 10× steps) adjust parameters live in a playing set
without re-evaluation. An opt-in human walk (`make effects-wizard`) covers the
command, picker and sliders; see
[`docs/EFFECTS_MANUAL.md`](EFFECTS_MANUAL.md).

### Global mixer presets (opt-in)

`:StrdlMixer [preset|off|toggle] [static|sliders|toggle]` or `<leader>sP`
applies an opt-in global mixer using the pinned Strudel `bus`, `busgain`, `dry`
and `s("bus")` controls (ADR-0094, ADR-0095, ADR-0099). Built-in presets are
`dry`, `studio` and `warm`; generated `:StrdlScaffold` templates embed the
sliders `studio` mixer; `<preset> toggle` (for example `:StrdlMixer studio
toggle`) switches that preset's sliders/static variant while keeping the last
tuned value in the parent method, changing the buffer and evaluating it. Bare
`toggle` removes the block and restores its remembered preset, variant and
live bus slider values on the next call, while `off` removes it and keeps the
same memory. No preset name refreshes an active block after tracks are added
or removed, or restores the remembered setting when none is active. Any apply,
swap or removal is one undo step; the `:StrdlMixer` command then evaluates the
whole buffer, while the `strdl.mixer` core API never evaluates or starts a
set (ADR-0102). `sliders` is the default variant; `static` renders fixed
values.
The variant renders bus chains, dry stem gains and send `busgain` levels with
fixed values or live bounded `slider(...)` calls (keeping `.dry(0)` fixed on
send stems); long slider lines
place unnamed bars on one aligned virtual row below their definition, and each
send stem carries EOL virtual text naming its bus effect chain. Each audio
instrument gets a `const <name>Mix = stack(...)` definition with a
dry-compensated stem and one `<var>.bus(id).busgain(level).dry(0)` stem per
nonzero send (unsent instruments get a dry-only `.gain(1)` stem) in buffer
declaration order. `arrange` entries reference those mix patterns so only the
arranged section plays, and each bus renders its vetted chain once via
`s("bus").n(id)<chain>`.

`:StrdlMixerBus [effect]` adds a vetted effect bus on top of the active preset
(no argument opens the fuzzy effect picker over `strdl.effects`) and wires
every audio instrument to it at `0.25` with dry compensation; the default
`studio` mixer is created first when none is active, and added buses survive
refresh, swap and toggle within the buffer (bus cap 16).

Projects can add bounded presets in `.strdl/mixer.json` with a `presets`
object mapping a preset name to `{ "buses": [{"name", "chain", "variant"?}],
"sends": {"<instrument>": {"<bus>": 0..1}} }`. Chain names must come from
the vetted effect library; no arbitrary code is accepted. See
[`docs/MIXER_MANUAL.md`](MIXER_MANUAL.md) and the opt-in `make mixer-wizard`.

`:StrdlScaffoldSection` with no argument reports the section currently playing
using the runtime clock (`cps * time`) once the set is running, or says so
plainly when the clock is unavailable; pass a cycle number to inspect any bar.

**Start-of-set path:** `<leader>sW` (or a bundled style via
`:StrdlScaffoldWizard`) inserts and previews the scaffold; then `<leader>sg`
(`:StrdlGo`) enables inline visuals, starts the hidden runtime, grants this
session's audio consent and evaluates the whole buffer in one chain.

The three motif styles are `simple` (plain scale degrees), `syncopated` (rests
`~`, nested groups `[...]`, stretch `@`) and `polyrhythmic` (euclidean `(3,8)`,
`*<1 2>` tempo modulation, simultaneous `[2,4]` events). All choices are
ephemeral per insert — no config is changed — and cancelling any prompt leaves
the buffer untouched. Each section stays evaluable on its own, but fragment
evaluation does not hush the previous set; use `:StrdlHush` when switching
sections by hand. Neither command evaluates, grants consent or starts a
session, and the inserted source is plain text you edit in the buffer.

Two shipped entries load official sample maps from URLs; they are tagged
`network` and say so in their descriptions. Picking never fetches or evaluates
anything, but evaluating one of those patterns needs network access. The other
entries use preloaded sounds and work offline. See `snippets/README.md` for the
full provenance table.

Open the picker with `:StrdlSnippets [filter]`, `<leader>sn`, or
`:Telescope strdl snippets` when Telescope is installed. Without Telescope,
`vim.ui.select` offers the same actions:

| Action | Result |
| --- | --- |
| `new_buffer` (default) | Open the snippet in a new `.strudel` buffer with full Tree-sitter/LSP support |
| `insert_at_cursor` | Insert contents at the cursor as one undoable change |
| `preview_only` | Preview without changing the current buffer |

In the Telescope picker `<CR>` runs `new_buffer`, `<C-i>` runs
`insert_at_cursor`, and `<C-p>` runs `preview_only` (local to that picker).
**Picking never evaluates code.**

### 9.2 Samples

`:StrdlSamples [filter]` browses all available sample sources:

- trusted local audio files under `workspace.sample_root` (default `samples`,
  relative to the project root), with `sample:<workspace-relative-path>` ids;
- the seven network sample maps registered by the hidden runtime when
  `runtime.network.sample_maps = true` (default), whose rows insert
  `samples('<url>')`; with `false` this group is absent and the sidebar Sounds
  section lists no pre-registered maps;
- sample-focused shipped snippets (banks, sample numbers, official sample maps);
- sample-tagged examples from the offline Strudel reference.

Virtual rows need no trust grant and are sorted after local files. Passing
`'local:'` to `strdl.samples('local:', opts)` keeps the older local-files-only
view; `strdl.samples('all:', opts)` is the default used by the command and
`:Telescope strdl samples`. `strdl.samples_available(opts)` still lists only
local files. Browsing never fetches or evaluates; evaluating a network-map row
may fetch audio and is an explicit user action. At engine startup the hidden
page registers the seven maps from `raw.githubusercontent.com` and emits one
non-modal `sample_maps_network` entry in `:StrdlLogs`; set
`runtime.network.sample_maps = false` before starting the runtime to skip all
network map registration (startup-only; synth sounds still work offline). See
[ADR-0031](adr/0031-network-sample-maps.md) and
[ADR-0053](adr/0053-unified-sample-picker.md).

`:StrdlVoices [insert|swap|preview] [filter]` / `strdl.voices(opts)` browses
1,059 offline, name-only `s("...")` voice handles generated from the pinned
`strudel-lsp-server@1.9.4` snapshot (`strudel-samples-2026-12-25`, ADR-0103).
It opens the built-in rounded fuzzy float picker with a live preview float,
matching `:StrdlScaffoldWizard` (no Telescope or `vim.ui.select` needed). The
default action follows the cursor: `swap` inside a quoted `s("...")` or
`sound('...')` literal, `insert` elsewhere. Swapping a known handle seeds the
fuzzy prompt with its category (for example `bd` → `uzu-drumkit`) so sibling
voices appear first; backspace clears it. The float is in insert mode for
typing the query while the title and preview show the active action. An
optional leading `insert`,
`swap`, `preview` or `preview_only` keyword overrides that default; remaining
words are the filter. `<Tab>` cycles actions inside the float, updating its
title and preview; `prompt_action = true` in the Lua API forces an action
float. `<Esc>` cancels. Actions: `insert` puts `s("<voice>")` at the code
cursor; `swap` replaces the handle under the cursor inside `s("...")` or
`sound('...')` (preserving quote style, mini-notation tokens and trailing
chain calls in one undo step); `preview_only` shows the resulting line.
Outside a quoted literal, explicit `swap` refuses with a WARN notice before
opening a picker. Browsing never
fetches maps or audio, evaluates or grants consent. In the sidebar Sounds tab,
Voice Categories folders use the same folder icon as the Reference tab, while
each voice handle is prefixed by the Nerd Font waveform glyph (`md-waveform`,
`U+F147D`, ASCII `*` fallback). Categories
mirror the seven map sources plus four offline voice groups (`soundfont`,
`synth-waveform`, `synth-noise`, `zzfx-synth`); their indented handle rows use
a distinct theme-linked highlight (`StrdlSidebarVoice`). Categories with more
than 60 handles whose names carry a shared prefix before `_` (69 drum-machine
families in `dough-tidal-drum-machines`, 18 in `dough-vcsl`) nest derived
family subfolders (`StrdlSidebarFamily`, distinct from both the main folder
and handle highlights). `soundfont` gets 16 General MIDI program-family
folders and `todepond-bank-aliases` gets 23 maker-prefix folders, replacing
their former uncollapsible overflow rows. Expanded family handles render in
aligned blocks directly beneath their own folder column, one indentation step
deeper, up to six handles per column with a bounded `+ N more` note.
Derived family folders and their handle rows pack into one to four columns
using the same width-driven grid as Reference methods. `h`/`l` and
`<Left>`/`<Right>` step one folder or instrument column per press (not one
character); on the header tab row they switch sections immediately, and cursor
hover, `K`, `<CR>`, `i` and mouse clicks resolve the column under the cursor.
Hover or `K` on a derived family subfolder shows the same compact context
float as its inner handles: family name, a short description, derived voice
roles (for example `bd`, `sd`, `hh`) and one Strudel-highlighted `## Example`
call; a handle uses its own `s("<name>")` call as the example. Flat handles
show a short description and the same highlighted example. `o`, `<CR>` and `/`
toggle and filter folders, and map-derived folders disappear when
`runtime.network.sample_maps = false`.
Network Sample Maps sits at the bottom of the Sounds column, after the custom
map rows.

`runtime.network.websocket = false` by default (R-135, ADR-0076). Set it to
`true` before starting the runtime to opt into upstream `websocket(addr)`,
which exposes the latest JSON message from a `ws:` or `wss:` server as a Strudel
signal. Any host is allowed when enabled, so treat enabled sessions as
outbound-network capable. Use **single-quoted** URLs (or `// mini-off`), for
example `websocket('ws://127.0.0.1:3000/state').note('c4')`, because
double-quoted strings are parsed as mini-notation by the pinned transpiler.
The bridge caps connections at 8, messages at 64 KiB and reconnects at 5 per
address, emits `websocket_event` lifecycle lines in `:StrdlLogs` (no payload
contents), and closes sockets on `:StrdlStop`, `:StrdlHush` and re-evaluation
that no longer references the address. When disabled, calling `websocket()`
fails loudly with an `ADR-0076` policy error and opens no socket.

### 9.3 Project config and trust

A project may contain a data-only `.strdl/config.json` (configurable through
`workspace.config_file`). Accepted keys are `config_version`, `snippet_dirs`,
`sample_root`, and numeric `audio.gain` / `audio.output_latency_ms`. No
executable JavaScript, command strings, or code paths are allowed. Precedence
is **defaults < project config < explicit `setup()` options**; explicit setup
always wins, including after `strdl.workspace.reload()`.

`snippets.trust_external` controls paths outside trusted roots:

- `warn` (default): require explicit acceptance through
  `strdl.workspace.accept_external(path)` (aliased as
  `strdl.workspace.trust(path)`) for the current session.
- `deny`: refuse new external paths and new acceptances; roots accepted earlier
  in the session remain trusted until it ends.
- `allow`: accept them by configuration.

Accepting a directory also accepts its descendants; symlinks are resolved
before comparison. Every decision produces a structured log entry. Recents
(20 max) and favorites (100 max) are workspace-scoped and versioned under
`stdpath('data')/strdl/workspace/`; set `workspace.store_state = false` to
disable writing them.

### 9.4 Sidebar

The sidebar is enabled and opens automatically on `.strudel` / `.strdl`
buffers by default (`reference.sidebar.auto_open = true`, ADR-0069); it opens
without stealing focus and skips scratch buffers. Set
`reference.sidebar.auto_open = false` to keep it available on demand through
`:StrdlSidebar`, or `reference.sidebar.enable = false` in `setup()` to disable
it completely. Run `:StrdlSidebar` to open the right-hand `strdl://sidebar` as a
normal vertical split. It is resizable with `:vertical resize 52`,
`<C-w>>` /`<C-w><`, dragging the split border or the sidebar's own left edge,
or these keys while the cursor is in the sidebar: `+` /`-` step by 2 columns,
`[` /`]` step by 12 columns (half a reference method column), `m` / `M` snap
to the minimum (36) or maximum (100), and `<leader>1` ..`<leader>4` snap to
the narrowest width showing 1, 2, 3 or 4 reference method columns
(36, 50, 74, 98). Bare `1` ..`4` are left free so `<count>j/k` still works.
Widths below 36 columns are clamped so tab titles stay whole in at most two
rows and single-column reference entries never wrap; the same bound applies
to `setup()` and live resizing. `:StrdlSidebar` leaves the cursor in the
sidebar when it opens: the Reference section starts on its first category
folder, skipping the tab row and headings, while other sections keep the
cursor on the active tab. The
`strdl.sidebar.open()` API still keeps focus in the calling window, and
`strdl.sidebar.focus()` moves it explicitly. Hover and preview floats never take
focus. Sidebar, float, picker and dashboard `Strdl*` highlight groups link to
standard Neovim groups (`Title`, `Directory`, `Diagnostic*`, `PmenuSel`,
`WinSeparator`, …) with `default = true`, so they follow the active
colorscheme and any user override wins; canvas visualizer colours remain
pattern data. Clicking another window while the
sidebar holds the cursor still moves focus and the cursor to the clicked line,
as it does anywhere else in Neovim. It needs no third-party plugin. When
nvim-web-devicons is already installed, Patterns file rows and Reference method
rows use its icons and highlight colours; otherwise the built-in text icons are
shown. Folder rows use a folder icon (a devicons `folder` override when present,
otherwise the built-in glyph). The default width is 54 columns so the
whole tab row fits on one line; narrower widths wrap the five titles into at
most two rows, splitting only between titles, and a separator line divides the
header from the section content. On the Reference tab the `## Current` row and a
second separator stay pinned with the tab rows, so only the catalogue below that
separator scrolls. `<Down>` /`j` and `<Up>` /`k` jump to the next or previous
useful row in every
section, skipping blank lines, the header separator, `##` titles, and the
Settings group labels (`runtime:`, `visual:`); in
Reference the first stop below the header is the Controls folder (the pinned
Current row is skipped), and `k` from
there returns to the header. `G` jumps to the last useful row instead of the
buffer end; a row near the bottom is centred so it stays above the pinned
footer, which keeps the `Press ? for help` hint visible at any
sidebar height. Switching
sections (by tab click, `1` -`5`, `<Tab>` /`<S-Tab>` or `<` /`>`) starts the
cursor
at the tab row of the newly opened tab, in both directions, except Reference
which starts on its first category folder. A clickable tab row switches between
five sections:

- `patterns` — trusted `.strudel` /`.strdl` files under the workspace root and
  configured snippet roots; folders are prefixed by a folder icon and fold with
  `<CR>` /`o`, `h`, and `l`. `<CR>` on a file opens it without evaluating it.
  `p` or `P` previews the file under the cursor in a non-focusing float that
  follows the cursor as you move with the arrow keys; press it again to close.
- `sounds` — local sample files from `workspace.sample_root`, a small offline
  synth list, voice categories, and the network sample maps registered by the
  hidden page (the sidebar displays them but never fetches them). `p`/`P` and
  `<CR>` preview a sound snippet or provenance in a small float beside the
  sidebar (never a code buffer); `i` inserts the snippet at the code cursor
  with the same put semantics as Reference examples.
- `reference` — Current, Reference, and Resources. Current stays pinned at the
  top with the tab row, closed off by a separator before the scrollable
  catalogue. Every Controls,
  Pattern, Samples, Signal, Tonal, Visual and Web Audio method is listed;
  nothing
  is omitted. Visual covers the seven inline graphics calls plus the upstream
  `draw` methods `pianoroll`, `pitchwheel`, `spiral` and `wordfall`; those are
  REPL visuals, so use the `_` -prefixed calls for inline frames. Categories
  start closed, are prefixed by a folder
  icon, and use the same `<CR>` /`o`, `h`, and `l` keys as pattern folders.
  Method
  rows show an icon and the name. Hovering previews the full method doc in a
  float; `<CR>` opens
  that doc in the code window, `i` inserts its first example at the code cursor
  as one undo block (no evaluation); for a method with no example it appends a
  minimal chain call built from the argument types. Local resource guides
  (Inline visuals, Image backend setup, Info and health, Dashboard, Tutorial)
  open in floats that `q` closes; the info, dashboard and tutorial floats show
  the same reports as `:StrdlInfo`, `:Strdl` and `:StrdlTutorial`. `/`
  opens a one-line live filter prompt: matches narrow as you type, searching
  names and synonyms with case-insensitive fuzzy (in-order character) matching;
  categories with matches open while the filter is active and close again when
  it is cleared, leaving stored folds unchanged;
  the active filter row is skipped by `j` /`k`; Enter keeps the query, Enter
  without edits clears it, and Esc or `<C-c>`
  cancels it, restoring the query active before the prompt or, after a clear,
  the last query cleared by an unedited Enter. Float text wraps to fit; titles
  and `##` sub headings are coloured. Entry tags are coloured and right-aligned
  on the title line when they fit, `Synonyms:` is followed by a blank line, and
  in `## Arguments` keys and value types are coloured while descriptions stay
  plain, with another blank line before `Returns`. Example floats and the
  `## Examples` sections of detail, hover, and popup floats use the pinned
  Strudel Tree-sitter parser for syntax highlighting when it is available and
  stay plain text when it is not. Strudel examples with several chained methods
  are formatted one method per line and never split inside a call or a quoted
  string. Labelled fields in every float (`Config path:`, `Type:`, `Current:`,
  `Synonyms:`, `source:`, `Waveform:`, `Alias:`, `Path:`, `Command:`) colour
  only the label with the same overridable `StrdlConsoleKey` group used by
  sidebar key rows; values stay plain, typed arguments keep their own key/type
  groups, and a label wrapped alone on its line is still coloured. The local
  guides
  colour their title, numbered steps, commands, widget calls, dotted config keys
  and quoted literals so the technical tokens are easy to pick out from prose;
  `<leader>` shortcuts are coloured as whole sequences such as `<leader>sE`,
  not just the prefix. The info and dashboard guides colour their titles, field
  labels and key hints.
  Map, synth and file-preview floats colour their key hints, the filter and
  value
  prompts colour their border titles, and the audio/choice picker colours its
  key legend.
- `settings` — a config summary, the web REPL settings mirrored in three groups
  (`Audio`, `Editor`, `Behaviour`), plugin-only editable settings, the existing
  safe actions (mute, auto-eval toggle, audio consent), and deduplicated live
  runtime status, advisory counters and event schemas. Live status holds only
  dynamic values with no matching config row, so nothing is repeated; it
  refreshes on runtime status changes, save-triggered eval and auto-eval,
  visuals or mute toggles, and on `R`. The planned redesign of this pane is
  tracked as R-151 in `docs/ROADMAP.md`.
  The summary puts each key/value pair on its own row; `runtime` and `visual`
  are group rows with their nested keys indented and coloured by the
  overridable `StrdlConsoleSubKey` group, while top-level keys keep
  `StrdlConsoleKey` and values stay plain.

  Every settings row, including the config overview, opens the same hover
  float as Reference when the cursor rests on it or on `K`: the config path,
  type, current value and a local explanation. Hover and detail floats clear
  the sidebar's relative-number statuscolumn, so no line digits appear in
  them. Overview rows are marked display-only.

  The Settings tab is compact and deduplicated: browser-editor placeholder
  rows handled by Neovim are omitted, and paths already listed under Editable
  Settings appear once. Web REPL audio rows with a real equivalent are editable
  on `<CR>`: boolean rows toggle and number/text rows prompt. Choice rows —
  logs target, sidebar default_section, auto-eval mode and the display-only
  audio engine target — open the same float picker with the current choice
  highlighted; only the editable ones change config. The audio device row opens
  a float picker of detected system outputs instead: `j` /`k`, arrows and the
  mouse move and scroll the selection, `i` opens a filter row for incremental
  typing, `<CR>` selects, and `Esc` /`q` cancel. `Default` clears the override,
  and an unmatched typed name is used verbatim. Outputs are discovered with
  local read-only commands (`pactl list sinks`, then `aplay -l` on Linux,
  `system_profiler SPAudioDataType` on macOS); no browser or network is
  involved, so the picker works with `runtime.enable = false`.
  Audio output device, maximum polyphony and multi-channel orbits are
  session-only `config.set` edits; the hidden engine receives them on the next
  `hello` /`connect`, so a connected session keeps its current values until it
  reconnects. Editable Settings values are aligned in one column; auto-eval can
  only refresh a running set, never start one. `More Settings` is a highlighted
  fold control (▸/▾) that reports how many rows are hidden and folds the two
  behaviour UI toggles;
  `Hide action buttons` hides the Actions subsection; `Zen Mode` shows only the
  web REPL rows; and `Reset Settings`, shown in red at the bottom of the
  section, restores session-only edits to `setup()` defaults. It is not pinned
  in the footer; use the section row to reset. None of these write a config
  file. Plugin-only editable settings
  keep their previous behaviour: boolean rows toggle on `<CR>`, other rows
  prompt, and width, relative numbers and inline visuals apply immediately.

- `export` — the configured `runtime.io.export.dir` and the WAV/PNG/event
  gates as local read-only rows, plus three actions that call
  `strdl.export_wav/png/events`. Disabled kinds are labelled disabled; opening
  or selecting a row never exports, and the active session gate is checked
  when an action runs.

   The `patterns` section is a directory tree and the `reference` catalogue is a
   set of foldable categories: `<CR>` or `o` toggles a folder/category, `h`
   collapses it, and `l` expands it; `<Tab>` still switches tabs. Folders and
   categories carry a folder icon. File and method rows show a devicon (or the
   built-in text icon) and, for files, when available, a local git marker (`M`,
   `A`, `?`) and an open-buffer diagnostic marker (`E`, `W`, `I`, `H`). Git
   status is one local `git status` call per refresh and fails soft outside a
   repository; diagnostics only cover files already open in a buffer, since
   unopened files have no LSP diagnostics. Hovering a file previews its first
   lines in the existing hover window. Closing the sidebar returns focus to
   the window that was current when it opened, and the split resists being
   shrunk by other windows. Resource guides open in the code window; `q` or
   `<Esc>` in a guide closes it and returns focus to the sidebar.

Section headings (`## ...`) are highlighted; horizontal rules follow the
sidebar's split-edge colour through the overridable `StrdlSidebarSeparator`
group, and unselected tab titles use the muted, overridable
`StrdlSidebarTabInactive` group while the active tab keeps `StrdlSidebarTab`.
Switch tabs with `<Tab>` / `<S-Tab>`
or `<` / `>` for next / previous section, or a mouse click on the tab row.
Digits
are deliberately not tab shortcuts: with relative line numbers on, `5j` or `3k`
jumps that many useful rows. On the top row, `<Left>` / `<Right>` select one tab
at a time
(wrapping) without changing sections, and `<CR>` confirms the selection;
elsewhere the arrows still move one character. Moving the cursor onto a
reference method row opens an immediate LSP-style
markdown hover placed beside the left edge of the sidebar, not over it. For
other rows press `K` to show their details:
reference methods show their full description, parameters, aliases, and
examples; patterns, sounds, resources, toggles, and settings show their own
details. The hover never takes focus and closes when you leave the sidebar
window or close the sidebar. `q` dismisses an open hover or preview float first;
only a second `q` with no float open (or `<Esc>`) closes the sidebar. A
dismissed
float stays hidden through ordinary cursor movement, including `<Up>` /`<Down>`
and `j` /`k`; press `K` to bring it back. `reference.sidebar.default_section`
(default `reference`), `width`, `follow_cursor`, and `icons` are validated
config keys. `follow_cursor` defaults to `true`: the Current row follows the
word under the code cursor after a short debounce; set it to `false` to pin only
through the API. Set `reference.sidebar.icons = false` to keep the built-in
ASCII fallback glyphs even when nvim-web-devicons is installed; the toggle is
also available in the settings section and applies on the next refresh.
`relative_numbers` is a validated boolean key too, on by default: the sidebar
shows relative line numbers that count only rows `j` /`k` visits, so a counted
jump lands on the row with that number; layout rows show no number. `N` toggles
them for the session. In a wide Reference layout `h` and `l` step between method
columns; folder folding is `o` only, and `n` / `d` create a new file or folder
in the current Patterns folder. The same toggle is an editable Settings row, and
`strdl.sidebar.toggle_relative_numbers()` exposes it in Lua; none of these write
a config file. The content split does not wrap rows, so the pinned header covers
exactly the pinned buffer rows instead of letting Current appear again below it.
`:StrdlSidebar <section>` opens the sidebar, switches tabs, and leaves the
cursor
in it. A small footer pinned to the bottom of the sidebar keeps
`Press ? for help` in view in yellow above a separator like the header; on a
short window the separator is dropped before the hint. Press `?` in the
sidebar for a floating list of every implemented keybind with the keys
highlighted;
`q`, `<Esc>`, or a cursor move closes it. On a pattern row, `s` or `S` opens
that file in a vertical split, while `<CR>`
opens it in the code window; `q` there restores the buffer that was open, so
closing a pattern never leaves the sidebar as the only split. On the Dashboard,
Info and health, or Tutorial resource row, `s` or `S` opens that named scratch
buffer in a vertical split. On Help reference, `s` or `S` opens the user manual
in a vertical help split, while `<CR>` opens it without splitting. `<CR>` on
Info and health, Dashboard or Tutorial opens that report in a guide float
instead; `s` or `S` still opens the split. Neither key changes the sidebar
width: the code area is split as you arranged it.
`:StrdlSidebar <word>` shows only a compact bottom-right popup with that
word's reference detail; the full sidebar stays closed and the popup closes on
cursor movement or `q` / `<Esc>` / `<CR>`. Use `strdl.sidebar.pin(word)` to set
the default word for `strdl.sidebar.detail()` and `strdl.sidebar.example()`;
by default the code cursor updates it; `reference.sidebar.follow_cursor = false`
disables that update.
`:StrdlReference [filter]` searches the
reference catalogue with Telescope, or with a built-in incremental fuzzy float
picker when Telescope is not installed: type a query to narrow results while
the preview shows method detail with the same key-label highlighting as the
sidebar floats. Enter finishes filtering without closing the picker;
`j` /`k` or `<Up>` /`<Down>` then scroll the results, `<CR>` shows the entry,
and `<C-i>` inserts its first example at the cursor, or a generated chain call
built from the argument types when the entry has no example. Snippet and sample
pickers keep the
`vim.ui.select` fallback. See ADR-0043 and
`docs/archive/plans/SIDEBAR_TABS_PLAN.md`.

---

## 10. Capture, export, and external I/O

All exports are explicit, local-only, and disabled by default. Enable them
individually under `runtime.io.export` (`wav`, `png`, `events`) and choose a
directory with `runtime.io.export.dir` (default `.strdl/export`). Client and
helper both reject paths outside that directory with `path_outside_export_dir`.
Omitting a path writes a default filename in the export directory.

| Command | Lua API | Result |
| --- | --- | --- |
| `:StrdlExportWav [path] [key=value ...]` | `strdl.export_wav({ path?, session?, cps?, begin?, end?, sample_rate? }, cb)` | Render the active pattern to WAV and reinitialize audio afterward |
| `:StrdlExportPng [path]` | `strdl.export_png({ path?, source?, window? }, cb)` | Helper-side local PNG export for `draw`/`hydra` (not a visual snapshot) |
| `:StrdlExportEvents [path]` | `strdl.export_events({ path?, session? }, cb)` | Redacted structured events as JSONL |

WAV export accepts optional render knobs after the path:
`:StrdlExportWav pattern.wav cps=2 begin=0 end=4 sample_rate=44100`. `cps` must
be positive, `begin` non-negative, `end` greater than `begin` with a span of at
most 64 cycles, and `sample_rate` an integer in 8000..192000. Invalid values are
refused before any control request; omitted knobs keep helper defaults. The
opt-in `make real-export-wav` check accepts the same values as
`STRDL_EXPORT_CPS`, `STRDL_EXPORT_BEGIN`, `STRDL_EXPORT_END` and
`STRDL_EXPORT_SAMPLE_RATE`.

Event logs contain only redacted structured fields — never composition code or
base64 frame payloads. WAV export still requires `:StrdlEnableAudio` before a
live set.

OSC and WebMIDI are separate opt-ins, off by default:

```vim
:StrdlConfigureOsc on 127.0.0.1 8080
:StrdlConfigureOsc off
:StrdlConfigureMidi on
:StrdlConfigureMidi off
```

No socket is opened and no MIDI access is requested until these commands (or
their API equivalents, `strdl.configure_osc` / `strdl.configure_midi`) are
used. Quit/close releases configured peers.

### 10.1 Strudel send surface at the pinned versions

The helper OSC path above is a WebSocket from the Node helper to a configured
local host/port. It is not Strudel's SuperDirt `.osc()` output. The pinned
`@strudel/web@1.4.0` exports MIDI send controls (`midiport`, `midichan`,
`midicmd`, `control`, `ccn`, `ccv`, `nrpnn`, `nrpv`, `progNum`, `sysex`,
`midibend`, `miditouch`) and OSC address controls (`oschost`, `oscport`). It
does not export `.osc()`: evaluating
`note("c4").oschost("127.0.0.1").oscport(57120).osc()` in the hidden engine
fails with `...osc is not a function`. Upstream examples showing `.osc()` target
a different package version or an external SuperDirt/OSC bridge and are not
supported here; the offline reference labels those examples accordingly. Send
controls remain opt-in and default-off, and no enable persists across sessions.

Validated audio knobs — `runtime.audio.max_polyphony` (16),
`multi_channel_orbits` (`false`), `audio_device_name` (`false`), and
`disable_worklets` (`false`) — are forwarded in `hello` /`connect` and applied
only when the handshake reports `@strudel/web` 1.3.0 or newer. Older or
unresolvable versions leave the engine configuration unchanged and emit an
`audio_knobs_ignored` warning. `custom` and `noop` providers ignore them safely.

### 10.2 Sending Strudel audio to a DAW

There is no "send to DAW" message in the Strudel protocol. Strudel audio is
Web Audio inside the hidden Chromium, so the practical output path is the
system audio device: pick an output that the DAW also listens to. This is an
opt-in, default-off use of the existing `audio_device_name` and
`multi_channel_orbits` config; nothing is routed implicitly and no protocol
version, dependency, network path or device change is introduced.

**Selecting the device.** `runtime.audio.audio_device_name` defaults to
`false`, meaning the system output. Setting it to a name makes the helper
call Web Audio `setSinkId()` on `initAudio` (only when the handshake reports
`@strudel/web` 1.3.0 or newer). Names come from the local, read-only discovery
in `strdl.audio_devices` (`pactl`/`aplay` on Linux, `system_profiler` on
macOS); the sidebar's "Audio Output Device" row opens a filterable picker.
That row is session-only: it does not edit your config file, and a change
restarts the engine to take effect. A missing device or a failed `setSinkId()`
only warns and falls back to the system output; some devices take a few
seconds before all channels are active.

**Linux (JACK or PulseAudio/PipeWire).** Create a virtual sink that both the
helper and the DAW can see. With PulseAudio/PipeWire, for example:
`pactl load-module module-null-sink sink_name=strdl_daw`. Pick `strdl_daw` in
the sidebar (or set `audio_device_name = 'strdl_daw'`) and record its monitor
source in the DAW. With a JACK setup, route Chromium's output ports into the
DAW instead.

**macOS (BlackHole or Loopback).** Install a virtual output device such as
BlackHole or Loopback and pick its name in the sidebar. In the DAW set that
device as an input; in Loopback, add Chromium as a source device. No plugin
code depends on either tool.

**Per-orbit multichannel routing.** Set
`runtime.audio.multi_channel_orbits = true` to map each orbit to its own
output channel, then confirm the channel count in the DAW. Both knobs remain
default-off and are forwarded in `hello` /`connect` only at the pinned
`@strudel/web` version; `custom` and `noop` providers ignore them.

**Verification.** The opt-in `node scripts/external-io-manual.mjs --tier T4
--run` wizard walks local device discovery, the session-only picker and the
audible send case I008. The operator verdict, or an explicit environment skip,
is recorded in `TEST_PLAN.md`. `make check`, `make verify` and CI never open a
real device or browser.

### 10.3 Receiving external audio is not supported

At the pinned `@strudel/web@1.4.0` the core pattern language has a
mic-oriented `audioin()` ugen (`AudioIn`). Evaluating it calls
`navigator.mediaDevices.getUserMedia()` with hardcoded constraints and no
device selection. Vendored evidence:
`runtime-helper/public/vendor/@strudel/web/dist/index.mjs:6995-7007` shows
`getAudioDevices()` itself calls `getUserMedia({ audio: !0 })` to enumerate
*output* devices, so bridging that upstream API would implicitly request
microphone permission and must not be enabled without an explicit capture
consent decision (R-130). Kabelsalat has a separate `audioin()` used inside
`K(...)` patches; the offline reference documents it as an effect input, but in
the pinned bundle `K(...)` compiles to a worklet whose input bus is fed from the
Strudel effects chain, not from a capture stream. Neither path provides a
general, DAW-routable audio-in.

The hidden Chromium grants media permission only through the explicit,
per-session `:StrdlEnableAudioCapture` / `strdl.grant_audio_capture()`
consent RPC (ADR-0072), which gates `audio.devices()` / `strdl.audio_devices()`
and the `audio_device_name` output-device path. `:StrdlEnableAudio` grants only
the output gesture (ADR-0012); playback consent alone never requests
microphone capture. The plugin never calls `getUserMedia()` itself, and no
input device is opened by `setup()`, the required test gate or CI. An
`audioin()` / `K(audioin()...)` pattern evaluated by the operator may prompt
or fail inside the browser, which has no visible window.

Conclusion: feeding DAW or virtual-input audio into Strudel is **not a
supported feature** at this pin. Adding it would require an explicit operator
decision, a per-session capture stream and track cleanup, and a structural
change to the `K(...)` worklet; the existing consent RPC grants device
enumeration only, not a DAW-routable input bus. The offline reference carries
the `K` entry with its `audioin()` effect example but no standalone `audioin`
entry.

### 10.4 Other live-coding input sources

The pinned `@strudel/web@1.4.0` scope is narrower than upstream docs suggest.
The table records what is actually reachable at the pin; none of these sources
opens a port, device or network path by default.

| Source | At the pin | Direction | Boundary |
| --- | --- | --- | --- |
| OSC (`:StrdlConfigureOsc`) | Plugin helper, opt-in | Send only | Local WebSocket transport; no pattern-level `.osc()` at the pin and no receive path |
| MQTT | Not in pinned build | Send only upstream | No receive API upstream; a new broker bridge would be required |
| `gamepad()` | Not in pinned build | Receive upstream | No controller in a hidden window; a new package and integration |
| Device motion | Not in pinned build | Receive upstream | No `DeviceMotionEvent` sensors in headless desktop Chromium |
| `mouseX` / `mouseY` | Available signals | Receive | Values are not live-driveable without a pointer-injection path |
| Kabelsalat `cc` / `clockdiv` | Inside `K(...)` only | DSL ugens | Not top-level inputs; no `bpm` API; Strudel tempo is `setcpm`/`cpm` |
| MIDI clock / transport | `midicmd` | Send only | No slave mode; `midin` / `midikeys` receive is R-100 |

OSC receive and MQTT receive are not upstream Strudel features. Adding either
would be a new bridge (transport, config, consent, bounded membership/rate
limits, cleanup and failure behavior), not a config toggle. Gamepad, motion,
MQTT and OSC packages are not dependencies of the pinned build; adopting one
needs explicit dependency approval and provenance review. No such bridge is
implemented, and no new config key or protocol message is added here.

### 10.5 MIDI input is not enabled by the helper gate

At the pin, `midin()` (CC values) and `midikeys()` (notes and velocities) exist
through `@strudel/midi@1.3.0`, a dependency of `@strudel/repl`. Kabelsalat
`midifreq`, `midigate`, `midivel` and `midicc` also exist as ugens inside
`K(...)` patches. `:StrdlConfigureMidi on` calls bare
`navigator.requestMIDIAccess()` and discards the result: it is an operator
opt-in gate, not a technical input/output boundary, and that same grant can
enumerate inputs.

Evaluated MIDI constructs request access on their own, independently of the
gate. `.midi()`, `midin()` and `midikeys()` enable WebMidi with `sysex: true`;
the Kabelsalat `Midi*` ugens call `requestMIDIAccess({ sysex: false })` and
attach to every current and future input. `WebMidi.enable()` opens all
enumerated input ports, `midin()` can fall back to IAC or the first port, and
`midikeys()` needs a started transport and stretches notes to a fixed length
(0.5 cycles by default) because superdough has no undetermined note durations.
No channel filtering is applied. `configureMidi(false)` does not revoke access
in the page, and there is no listener or port cleanup on stop, disconnect or
`VimLeavePre`. Vendored `@strudel/repl` does expose `midin` / `midikeys`
(`enableWebMidi`, `sysex: true` and `localStorage` state in
`runtime-helper/public/vendor/@strudel/repl/dist/index.js`), but the plugin
never calls them and the hidden Chromium has no MIDI input ports.

The hidden Chromium here exposes no MIDI ports; the opt-in `I005-midi-device`
case is recorded as an environment skip in `TEST_PLAN.md`. MIDI input is
therefore **not a supported path**: the plugin itself opens no input port, but
an evaluated MIDI construct can request access outside the gate. Implementing
it needs an explicit operator decision, a new ADR, a per-session input grant
with an explicit device and `sysex` choice, a gate in the evaluation path,
real cleanup, and deterministic fakes. The offline reference carries the
send-side MIDI controls plus the curated `midi` entry; `midin`, `midikeys`,
the Kabelsalat MIDI ugens and `initMidi` are absent, and adding them requires an
ADR-0039 provenance amendment before any generator or filter change.

### 10.6 Local preview of exported PNG and WAV

`:StrdlPreview [path]` (or `strdl.preview(path, callback)`) previews one
exported file inside `runtime.io.export.dir` — a relative filename is resolved
against that directory, and symlinks are resolved before containment checks.
PNG previews open the exported image inline through the `vim.ui.img` backend
only, in a read-only scratch buffer closed with `q` or `<Esc>`; there is no
text fallback (R-119). WAV previews decode and play the bounded file through
the hidden runtime's Web Audio context, so they require the same per-session
audio consent as any other audio start (`autoplay_consent_required` otherwise)
and never alter the Strudel pattern or scheduler. No file is written by preview
and no new export gate is added; GIF/video export remains deferred.

---

## 11. Configuration

Call `require('strdl').setup(opts)` once during startup, or pass `opts` through
your plugin manager. `config_version = 1` is the current root schema; omitting
it defaults to `1` with a non-modal notice, and an unsupported version is
rejected before any subsystem starts. Migration of legacy keys is in-memory
and data-only; user files are never rewritten.

The complete default schema follows; change only what you need.

```lua
require('strdl').setup({
  config_version = 1,
  filetype = 'strudel',
  extensions = { 'strudel', 'strdl' },

  parser = {
    abi = 15,
    pin = '3.0.2',
    language = 'strudel',
    scope = 'source.strdl',
    auto_install = false,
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
      chromium = false, -- false = auto-detect a system browser; or an explicit path
      launch_args = {},
      cdp_port = 0,
      feed_strudel = false, -- opt-in Hydra feedStrudel (R-130)
      soundfonts = { enable = false, dir = false },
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
    slider = { enable = true, mouse = true },
    -- Readability aids for opt-in full-window background visuals (ADR-0080).
    background = { scrim = true, high_contrast = true },
    source_highlight = {
      enable = true,
      highlight = 'StrdlVisualSource',
      max_entries = 256,
      fps = 30,
      arrange_announce = 'both',
    },
  },

  effects = {
    mixer = { enable = false, preset = 'studio', file = '.strdl/mixer.json' },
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

Important rules:

- Only `strudelLsp.diagnostics.enabled`, `strudelLsp.diagnostics.severity`,
  and `strudelLsp.inlayHints.enabled` are forwarded to the server. Do not
  invent other `strudelLsp` keys.
- `runtime.engine.autoplay_gesture` accepts only `false` or `'prompt'`;
  `true` is rejected.
- `runtime.provider` accepts `headless`, `custom`, or `noop`.
  `runtime.enable = false` and `provider = 'noop'` are first-class editing-only
  modes.
- `visual.inline.image_backend` accepts only `'vim.ui.img'` or `false`;
  `visual.image.fps` and `visual.image.max_frame_bytes` bound inline frames.
  Sources, layouts, native views, and accessibility glyph options were removed
  by ADR-0041 and are ignored with warnings.
- `runtime.engine.launch_args`, `runtime.engine.url`, and
  `runtime.engine.chromium` are operator-only escape hatches forwarded verbatim
  to hidden Chromium; they cannot be set from project config. Do not pass
  `--remote-debugging-*` flags or an external `url`: a debugging flag opens an
  unauthenticated local CDP listener, and an external page loads with the
  plugin's `window.strudelMirror` bridge attached. `CHROMIUM_PATH` likewise
  selects which executable is launched. Since `v1.8.0`, `setup()` and the helper
  reject `--remote-debugging-*` / sandbox-weakening flags, non-loopback `url`
  values, and nonzero `runtime.engine.cdp_port` (which remains inert; no CDP
  TCP port is opened, ADR-0071 / R-126).
- `ui.logs` accepts `quickfix` or `scratch`; `debug.level` accepts `debug`,
  `info`, `warn`, or `error`.
- Unknown keys produce a non-modal warning and are dropped — they are never
  forwarded to the server or helper.

The complete, authoritative default schema and migration notes are in
[`doc/strdl.txt`](../doc/strdl.txt) under `:help strdl-configuration` and in
[`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §3.

---

## 12. Commands, keymaps, and Lua API

### 12.1 Commands

| Command | Purpose |
| --- | --- |
| `:Strdl` | Dashboard/overview of session, consent, and visual state |
| `:StrdlInfo` | Show buffer, parser, LSP, runtime, and visual state in the read-only `strdl://info` scratch buffer |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `node`, `line`, `selection`, `mini`, or `buffer` |
| `:StrdlNew` | Open a new unnamed Strudel buffer aimed at the Strudel Vault for `:w` |
| `:StrdlMetadata` | Insert or update the `@strdl` metadata header in the current buffer |
| `:StrdlScaffold` | Insert the C major / 120 BPM intro/verse/chorus/outro `arrange` scaffold with a studio mixer at the cursor |
| `:StrdlScaffoldWizard` | Prompt for key, mode, motif style, tempo, meter, instruments and optional layers, then insert |
| `:StrdlScaffoldRetune` | Retune key and tempo of an existing scaffold without editing its motifs |
| `:StrdlScaffoldTempo {bpm}` | Set only the scaffold BPM constant without prompts |
| `:StrdlScaffoldLayer {layer} [on\|off\|toggle]` | Mute/unmute a layer or `all` without prompts |
| `:StrdlScaffoldHarmony` | Cycle the scaffold chord progression formula in place |
| `:StrdlEffect [chain] [static\|sliders]` | Apply, toggle, swap or clear a vetted effect chain on the instrument under the cursor; no argument opens the fuzzy picker |
| `:StrdlMixer [preset\|off\|toggle] [static\|sliders\|toggle]` | Apply, refresh, toggle sliders/static or toggle/remove an opt-in global mixer preset over shared Strudel buses; evaluates the buffer |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | Playback control |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Tempo and mute |
| `:StrdlStart` / `:StrdlQuit` / `:StrdlConnect` / `:StrdlDisconnect` | Session lifecycle |
| `:StrdlEnableAudio` | Grant per-session audio consent |
| `:StrdlEnableAudioCapture` | Grant per-session hidden-page capture consent for audio device enumeration |
| `:StrdlGo` | One-command first set: visuals on, start, audio consent, buffer eval |
| `:StrdlVisual [on\|off\|toggle\|hydra\|hydra background]` | Toggle visuals or select the opt-in Hydra inline/background source |
| `:StrdlVisualStop [source]` / `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Retired no-ops (image-only guidance; no summary or PNG) |
| `:StrdlExportWav [path]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Local exports |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | External I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers |
| `:StrdlVoices [insert|swap|preview] [filter]` | Offline name-only voice handle picker |
| `:Telescope strdl snippets` / `:Telescope strdl samples` | Telescope pickers (when installed) |
| `:StrdlToggleAutoEval` / `:StrdlToggleSaveEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback, save eval, and history |
| `:StrdlConsole` | Toggle the anchored bottom-right live console float |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance and health |
| `:StrdlMcpLookup` / `:StrdlMcpInspect` / `:StrdlMcpDoc <id\|uri>` | Read-only Strudel docs lookup, parse and full guide prose via opt-in MCP client |
| `:StrdlPerf` | Advisory budgets, counters, and queue depths |
| `:StrdlTutorial` | Offline command and shortcut cheatsheet |
| `:StrdlBootstrap` | Opt-in install of pinned LSP and parser |
| `:StrdlInstallRuntime` | Opt-in install of hidden-runtime helper npm dependencies in the plugin directory |

`:StrdlHealth` is an alias of `:checkhealth strdl`.

### 12.2 Default keymaps

| Mode | Mapping | Action |
| --- | --- | --- |
| Normal/Visual | `<leader>se` | Evaluate `auto` (Visual: selection) |
| Normal | `<leader>sE` | Evaluate whole buffer |
| Normal | `<leader>sS` | Stop |
| Normal | `<leader>sH` | Panic |
| Normal | `<leader>st` | Prefill `:StrdlTempo` from buffer BPM |
| Normal | `<leader>sm` | Toggle mute |
| Normal | `<leader>sd` | Toggle diagnostics |
| Normal | `<leader>sa` | Toggle auto-eval |
| Normal | `<leader>ss` | Start runtime and grant audio consent |
| Normal | `<leader>sl` | Start runtime, grant audio, and enable visuals |
| Normal | `<leader>sg` | `:StrdlGo`: visuals, start, audio, buffer eval |
| Normal | `<leader>sv` | Toggle visuals |
| Normal | `<leader>sn` | Browse snippets |
| Normal | `<leader>sM` | Add or update the `@strdl` metadata header |
| Normal | `<leader>sC` | Insert the song-structure scaffold |
| Normal | `<leader>sW` | Configure and insert the song-structure scaffold |
| Normal | `<leader>sU` | Retune the current scaffold's key and tempo |
| Normal | `<leader>sp` | Apply a vetted effect chain (fuzzy picker) to the instrument under the cursor |
| Normal | `<leader>s1`..`s5` | Toggle drums, bass, synth, counter, chords |
| Normal | `<leader>sb` | Open and focus the sidebar |
| Normal | `K` / `<leader>sh` | Hover (standard key / alias) |
| `gd` | Go to definition |
| `<leader>si` | Signature help alias (`<C-s>` is the Neovim default) |
| Normal | `<leader>sr` / `<leader>sc` | Rename / code action |
| Normal | `<leader>sy` / `<leader>sY` | Document / workspace symbols |
| Normal | `<leader>sx` / `<leader>sF` | Document highlight / format |
| Normal | `<leader>sci` / `<leader>sco` | Incoming / outgoing calls |
| Insert | `<C-s>` | Signature help (Neovim default) |
| Insert | `<C-x><C-o>` | Omnifunc completion (Neovim default) |

The LSP-related rows (`<leader>sh` through `<leader>sco`) are created only when
the server advertises the corresponding method. Set `keymaps.enable = false` to
suppress all default mappings, and `keymaps.textobjects = true` to enable the
optional `ic` /`ac` comment text objects. Neovim's built-in `gd`, `grr`, and
other `gr*` mappings are not overridden.

### 12.3 Lua API

```lua
local strdl = require('strdl')

strdl.setup(opts)
strdl.eval({ scope = 'buffer', bufnr = nil })
strdl.stop(); strdl.pause(); strdl.hush(); strdl.panic()
strdl.tempo(bpm); strdl.mute(state)
strdl.start(); strdl.quit(); strdl.connect(); strdl.disconnect()
strdl.grant_autoplay()
strdl.grant_audio_capture(); strdl.audio_devices()

strdl.visual.status()                 -- { enable, backend, session, image }
-- Retired compatibility no-ops (legacy args ignored; guidance only):
strdl.visual.show(opts)
strdl.visual.stop(opts)
strdl.visual.summary(opts)
strdl.visual.snapshot(opts)
strdl.visual.visibility(opts)

strdl.snippets.pick({ filter = nil })
strdl.snippets.available()
strdl.snippets.register_dirs(dirs)
strdl.metadata({ bufnr = 0 }, cb)      -- or { values = { title = ..., tags = ... } }
strdl.samples('all:', { filter = nil })      -- or 'local:' for files only
strdl.samples_available({})
strdl.workspace.reload(); strdl.workspace.state()
strdl.workspace.accept_external(path) -- alias: strdl.workspace.trust(path)

strdl.export_wav({ path = nil, session = nil }, cb)
strdl.export_png({ path = nil, source = 'draw', window = nil }, cb)
strdl.export_events({ path = nil, session = nil }, cb)
strdl.configure_osc({ enable = false, host = '127.0.0.1', port = 8080 })
strdl.configure_midi({ enable = false })

strdl.logs(); strdl.history(); strdl.info(); strdl.status()
strdl.transport_info(function(err, info) print(vim.inspect(info)) end)
strdl.transport() -- cached snapshot for a statusline
strdl.perf(); strdl.health(); strdl.health_report()
strdl.restart_lsp(); strdl.diagnostics('toggle')
strdl.toggle_auto_eval(); strdl.auto_eval_enabled()
strdl.set_save_eval(true); strdl.toggle_save_eval(); strdl.save_eval_enabled()
strdl.muted()
strdl.tutorial(); strdl.dashboard()
strdl.bootstrap({ assume_yes = true }); strdl.install_runtime({ assume_yes = true })
strdl.sessions() -- experimental listing
strdl.session.list(); strdl.session.get(name)
strdl.session.start(name); strdl.session.quit(name)
strdl.session.save(name, state); strdl.session.load(name)
```

#### Autocommands and events

There are exactly five user autocommands. Every payload includes
`version = 'strdl/1'` and `event = <User name>`:

| Event | Payload fields |
| --- | --- |
| `StrdlEvalPre` | `bufnr`, `range`, `scope`, `code`, `session`, `should_hush` |
| `StrdlEvalPost` | `bufnr`, `range`, `scope`, `ok`, `latency_ms`, `session`, `error?` |
| `StrdlRuntimeError` | `code`, `message`, `session`, `source`, `retryable?` |
| `StrdlLog` | `level`, `message`, `session`, `time`, `data?` |
| `StrdlStatusChanged` | `component`, `state`, `previous`, `session`, `provider`, `reason?`, `code?`, `attempt?`, `cause?`, `delay_ms?`, `signal?` |

Stable runtime reasons include `helper_exit`, `reconnect_attempt`,
`reconnected`, `reconnect_retry`, `reconnect_exhausted`, `handshake_failed`,
`protocol_version_mismatch`, `connect_failed`, `protocol_error`,
`consent_granted`, `consent_denied`, and `eval_rejected`. Each reason-bearing
transition has a matching `StrdlLog` entry with the same value in
`data.reason`; protocol errors carry only code and message, never payload
data.

`strdl.status()` and `strdl.health_report()` expose a versioned status schema
with fields such as `state`, `session`, `provider`, `consent`, `attached`,
`evaluating`, `pending_eval`, `reconnecting`, `reconnect_attempts`,
`event_queue_depth`, `control_queue_depth`, `auto_eval`, `muted`, and
`history_count`. `health_report()` returns a local JSON string with schema
`strdl/health_report/1`.

`strdl.transport_info(cb)` reads read-only clock/pattern state through the
existing helper status method; `strdl.transport()` returns the cached snapshot
for a statusline. The schema is `strdl/transport-info/1` with `state`,
`session`, `cps`, `time`, `started` and `pattern`. Unavailable fields are `nil`
in Lua (null in `strdl/1`), never zero or false. Nothing plays, grants consent
or evaluates.

`visual_image` is delivered through provider callbacks, not extra user
autocommands. Helper-internal `pattern_events` /`visual_status`/
`visual_visibility` events remain on the transport-only native stream and are
not rendered.

---

## 13. Health and troubleshooting

Start with `:checkhealth strdl`. It is the single best source of truth for
what is installed, what is connected, and what is missing. After a successful
start it prints the full negotiated handshake rather than guessing versions.

| Symptom | What to check |
| --- | --- |
| No audio after `:StrdlStart` | Consent state in health; run `:StrdlEnableAudio`, or configure `'prompt'` and accept. If consent is granted but playback is silent, restart the session (`:StrdlQuit` then `:StrdlStart`) so the helper relaunches Chromium without the browser-level mute flag |
| Sample patterns are silent (e.g. `s("bd")`) | The hidden engine registers upstream sample maps over the network; check connectivity to `raw.githubusercontent.com` and look for `sample_map_unavailable` in `StrdlLogs`. Synth sounds such as `s("sine")` still work without network |
| Completion does not work | `'omnifunc'` should be `v:lua.vim.lsp.omnifunc`; verify the LSP attach state |
| False `unknown-global` hints | Curated severity defaults downgrade catalog noise to hint; override via `lsp.settings.strudelLsp.diagnostics.severity` or `:StrdlDiagnostics mute`. Real `syntax-error` diagnostics are never filtered (ADR-0085) |
| Highlighting looks wrong | Use `:Inspect` / `:InspectTree`; check parser ABI and active queries |
| Evaluation refused for valid-looking code | Known grammar gaps; `runtime.safety.require_parse_ok` is `true` by default |
| Auto-eval changed playback | `auto_eval_mode` defaults to `refresh_only`; it cannot start a set |
| A fragment wiped named `$:` patterns | Fragments use `should_hush = false`; an unsafe fragment falls back to buffer eval |
| No inline image but audio works | Enable visuals with `:StrdlVisual on` (`:StrdlVisual` toggles), confirm the code has a graphics call, `vim.ui.img` is configured, and terminal graphics work; one notice is shown when rendering fails |
| Hydra is blank but audio works | Hydra needs WebGL and an explicit source selection (`:StrdlVisual hydra` or `hydra background`); no image is rendered without it |
| Image remains after disconnect | Inline images clear on disconnect/stop/quit; `:StrdlVisualStop` is a retired no-op |
| Snippet path rejected | `snippets.trust_external` mode; accept via `strdl.workspace.accept_external(path)` in `warn` mode |
| Helper reports a version mismatch | Confirm `config_version = 1` and `protocol_version = 'strdl/1'` |
| Helper exited unexpectedly | Check `StrdlStatusChanged.reason` and the matching `StrdlLog` entry |

Safety refusals and consent denials are structured log entries
(`data.kind = 'safety_refusal'` or `'consent_denied'`), not modal dialogs or new
autocommands. Never paste raw LSP stdout into an issue report: it is the
protocol stream and can contain composition text. Review helper stderr before
sharing it as well. Health checks report plugin conflicts (completion engines,
diagnostic consumers, image plugins, other `strdl` Telescope extensions, and
`<leader>s*` mappings) without auto-fixing them.

---

## 14. Development and testing

The [`Makefile`](../Makefile) is the canonical developer entry point; run
`make help` for the full list.

```sh
make test                       # deterministic Lua + Node helper specs (tests/run.sh)
make test-layer LAYER=picker    # one named layer
make check                      # Lua syntax + tests + tracked-file whitespace
make verify                     # check + structured :checkhealth strdl
make docs-tags                  # generate doc/tags locally
make dev-config                 # portable dev config using published npm packages
make install-runtime            # opt-in helper deps + vendored Strudel/Hydra assets
make dev-session                # isolated interactive Neovim feature check
make visual-session             # isolated interactive image-only visual check
make bootstrap                  # opt-in LSP + parser install
make parser-install             # explicit opt-in parser download/build
make helper-refresh             # opt-in helper reinstall + re-vendor
make perf-advisory              # local advisory timing, never a CI gate
```

Run `make install-runtime` once to install the helper dependencies and
re-vendor the local Strudel/Hydra assets; it is the opt-in equivalent of
`make helper-refresh`. Then `make dev-session` starts Neovim with an isolated
config directory, the plugin loaded from this checkout, and a Hydra/draw demo
pattern in `examples/hydra-demo.strudel`. The session exports `CHROMIUM_PATH`
when a system browser is found and starts the hidden runtime automatically; it
checks prerequisites but never installs or builds anything itself. Inside that
session, run `:StrdlEnableAudio` for sound, then `:StrdlEval` on a pattern with
a graphics call to see the inline image. If the runtime failed to start, the
session
prints the error instead of silently leaving evaluation unavailable.

`tests/run.sh` is the authoritative test gate. Named layers are `all`, `unit`,
`lsp`, `runtime`, `visual`, `picker`, `observability`, `workspace`, `io`, `ux`,
and `session`; `integration` is opt-in. It uses fakes only: no real browser,
visible window, LSP server, Telescope, network, or telemetry. Real
integration scripts under `tests/integration/` are opt-in (`STRDL_REAL_ENGINE`,
`STRDL_REAL_LSP`, `STRDL_REAL_TELESCOPE`, `STRDL_ABI_CHECK`) and never called by
`make test` or `make verify`. Required CI runs on Linux and macOS with Neovim
0.11 and current stable using Node 24; nightly Neovim, Node 26, and Windows are
advisory.

See [`docs/TEST_PLAN.md`](TEST_PLAN.md) for the gating policy and recorded
results, [`docs/RELEASE.md`](RELEASE.md) for release gates, and
[`docs/LOCAL_DEVELOPMENT.md`](LOCAL_DEVELOPMENT.md) for a portable development
setup.

---

## 15. Glossary

- **Buffer eval** — whole-document evaluation (`should_hush = true`); what a
  no-argument `:StrdlEval` does.
- **Fragment** — explicit node/line/selection evaluation composed with
  declarations and imports (`should_hush = false`).
- **Source** — helper-side transport label used to drive inline image emission;
  not a Neovim visual selector.
- **Visual image** — local PNG path plus `widget_type` and optional geometry,
  rendered inline by `vim.ui.img`; the only visual event.
- **Session** — named runtime ownership scope; `default` until multi-session
  support is defined.
- **Gesture / grant** — browser autoplay gesture; the explicit per-session
  grant is the only supported way to simulate one.
- **Refresh_only / autostart** — auto-eval modes: refresh a running set without
  starting one, or start explicitly. Neither mode auto-starts a set.
- **In_flight** — policy for queued evals; `latest` supersedes older work.
- **Protocol envelope** — versioned JSON-lines helper message, version
  `strdl/1`.
- **Reconnect** — bounded internal exponential retry after an unexpected
  helper exit; it re-handshakes and reattaches the engine.
- **Snapshot / summary** — retired visual commands and APIs that now only print
  guidance; no PNG, window, or text summary is produced. PNG export is separate.
- **Trust warning** — non-modal warning before a project supplies paths outside
  configured snippet/sample roots.

---

## 16. Other documentation

- [README](../README.md) — overview, quick start, and command summary
- [Vim help reference](../doc/strdl.txt) — authoritative in-editor reference
- [Product and technical specification](../SPEC.md) — requirements and locked
  decisions
- [Plugin skeleton and interface contracts](PLUGIN_SKELETON.md) — config schema,
  API, protocol
- [Implementation plan](IMPLEMENTATION_PLAN.md) — completed work-package record
- [Roadmap](ROADMAP.md) — future improvements and deferred work
- [Test and CI plan](TEST_PLAN.md) — test architecture and gating policy
- [Release notes and checklist](RELEASE.md) — release gates and compatibility
- [Local development](LOCAL_DEVELOPMENT.md) — portable development setup
- [Architecture decision records](adr/README.md) — design decisions and
  rationale
- [Changelog](../CHANGELOG.md) — user-visible changes
- [Contributor and agent rules](../AGENTS.md) — repository workflow
