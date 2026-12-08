# strdl.nvim User Manual

A practical guide to using `strdl.nvim` for [Strudel](https://codeberg.org/uzu/strudel)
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
| In-Neovim visuals | Draw/Hydra frame streams and a native pattern visualizer | Partly (native needs no image protocol) |
| Snippet/sample picker | Optional Telescope extension with a `vim.ui.select` fallback | Yes |

The layers degrade independently. If the runtime cannot start, editing,
highlighting, and LSP still work. If Hydra capture fails, audio and the native
visualizer still work. If Telescope is not installed, the built-in fallback
picker is used. There is no visible browser window in the normal workflow, and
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
- It does not guarantee Hydra output on a terminal without a usable graphics
  path; the native visualizer is the portable fallback.

---

## 2. Requirements

| Component | Requirement | Needed for |
| --- | --- | --- |
| Neovim | 0.11+; built-in `vim.lsp` (no `nvim-lspconfig` required) | Everything |
| Tree-sitter runtime | ABI 15 | Highlighting and structure-aware eval |
| `strudel-lsp-server` | `1.4.0` over stdio | Completion, hover, diagnostics, navigation |
| Node / npm | Node `^24 \|\| ^26`, npm `>=11 <12` (required by the published server; health reports the detected versions) | Language server and runtime helper |
| `tree-sitter-strudel` parser | `2.1.1` (language `strudel`, scope `source.strdl`) | Tree-sitter highlighting |
| Chromium | Local, CDP-capable, headless-capable | Hidden runtime and capture |
| Image backend | `vim.ui.img` (Neovim 0.13+), `image.nvim`, `ueberzugpp`, ANSI, or ASCII | Streamed draw/Hydra frames |
| `telescope.nvim` | Optional | `:Telescope strdl ...` pickers |

Linux and macOS are the first-release targets. Windows is later and
best-effort. The ANSI/ASCII and native visual fallbacks work even when no
graphics protocol is available.

Only two Tree-sitter query files ship with the plugin: `highlights.scm` and
`locals.scm`. Upstream provides no `injections.scm`, `tags.scm`, `folds.scm`, or
`indents.scm`, and the plugin does not invent them. Mini-notation stays opaque
string content; semantic meaning comes from the language server.

---

## 3. Installation and first-time setup

### 3.1 Add the plugin

lazy.nvim:

```lua
{
  'PedroZappa/strdl-nvim',
  -- ftdetect must run before FileType; do not lazy-load on FileType alone.
  lazy = false,
  opts = { config_version = 1 },
}
```

packer.nvim:

```lua
use({
  'PedroZappa/strdl-nvim',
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
npm install --global strudel-lsp-server@1.4.0
```

Or run the opt-in bootstrap command inside Neovim:

```vim
:StrdlBootstrap
```

`:StrdlBootstrap` asks for confirmation, installs the pinned server into
`stdpath('data')/strdl/npm` without changing global npm, and builds the pinned
Tree-sitter parser through the existing opt-in path. Nothing is downloaded,
installed, or built during `setup()`. From a shell the equivalent is
`make bootstrap` (which assumes yes).

### 3.3 Parser

An existing ABI 15 `strudel` parser on `runtimepath` is detected automatically.
To have the plugin build the pinned `2.1.1` parser, either set
`parser.auto_install = true` or call `require('strdl.ts').install()` (shell
equivalent: `make parser-install`). Building needs `npm`, `tar`, and the
`tree-sitter` CLI `>= 0.25`; it is never done implicitly.

### 3.4 Runtime helper and bundled Strudel assets

The runtime is optional. To use audio and visuals, install helper dependencies
from the lockfile and vendor the local Strudel bundles:

```sh
npm ci --prefix runtime-helper
make vendor-strudel
```

`make helper-refresh` runs both steps again after changing pinned versions.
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
state, consent state, visual backends, Telescope availability, snippet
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
6. Stop safely:

   ```vim
   :StrdlStop          " stop the scheduler
   :StrdlPanic         " cancel pending/auto eval, then mute, stop, and hush
   ```

7. Optionally add visuals:

   ```vim
   :StrdlVisual native     " works in any terminal, no image protocol needed
   :StrdlVisual draw       " draw canvas frames, if an image backend is available
   :StrdlVisual hydra      " Hydra/WebGL frames, if graphics support is available
   ```

8. When finished:

   ```vim
   :StrdlQuit
   ```

   This stops playback, closes visual windows, and kills only processes the
   plugin owns. `VimLeavePre` performs the same cleanup automatically.

Open `:StrdlTutorial` any time for the built-in quick-start lessons, or run
bare `:Strdl` for a dashboard of the current session, consent, and visual
state.

---

## 5. Editing: filetype, Tree-sitter, and LSP

### 5.1 Filetype and Tree-sitter

`.strudel` and `.strdl` files both get filetype `strudel`. Tree-sitter starts
with the ABI 15 `strudel` grammar. Folding uses `vim.treesitter.foldexpr`, and
incremental selection (`an`, `in`, `[n`, `]n`) can grow an eval target. The
default `commentstring` is `//`.

The grammar has known gaps that can produce genuine parse errors: object
shorthand, object destructuring, rest parameters and spread arguments, `&&`,
`||`, `??`, default imports, and mini-notation internals. Evaluation refuses
unsafe code by default (`runtime.safety.require_parse_ok = true`); the refusal
is a structured log entry, not a crash. Set that option to `false` only
deliberately.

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
formatting, monikers, or pull diagnostics from the server. Completion uses
Neovim's built-in omnifunc (`<C-x><C-o>`); `<C-s>` invokes signature help. The
published server advertises only `.` as a completion trigger character, so
built-in autocompletion appears after a dot (for example `note("bd").`), not on
every keystroke. There is no bundled `nvim-cmp`/`blink` engine; install one in
your own config if you want fuzzy completion-on-typing.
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
or an import. Built-in functions such as `note` and runtime-injected globals
such as `initHydra` have no workspace declaration, so `gd` returns nothing for
them — that is a server limitation, not a failed mapping. To read the Hydra
implementation, open the vendored helper assets directly:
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

```vim
:StrdlEval              " whole buffer
:StrdlEval buffer 12    " whole buffer 12
:StrdlEval selection    " current visual selection
```

```lua
require('strdl').eval()                             -- buffer, current buffer
require('strdl').eval({ scope = 'line' })           -- current line
require('strdl').eval({ scope = 'auto', bufnr = 12 }) -- explicit buffer
```

`<leader>se` uses `auto`; `<leader>sE` uses `buffer`. In Visual mode,
`<leader>se` evaluates the selection.

### 6.2 Buffer vs. fragment

Strudel's own editor evaluates the whole document, so `buffer` is the safe
default and uses `should_hush = true`: it replaces current patterns and clears
named `$:` patterns. Fragments (`node`, `line`, `selection`, `auto`) use
`should_hush = false` so named patterns are not wiped. With
`runtime.eval.fragment_context = 'definitions'`, top-level `const`/`let`/
`function` and `import` declarations are prepended to the fragment so
identifiers resolve. If composing a fragment is unsafe, evaluation falls back
to whole-buffer evaluation with a non-modal warning.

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
reads a previously saved state when asked.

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
- Health reports `not granted`, `prompt configured`, or `granted`.

There is deliberately no default keymap for consent — `:StrdlEnableAudio` is
explicit.

---

## 8. Visuals inside Neovim

Visual windows are named `strdl://visual/draw`, `strdl://visual/hydra`, and
`strdl://visual/native`, all with filetype `strdl-visual`. They are non-listed,
non-modifiable, wiped on close, and never mutate your composition buffer.

### 8.1 Sources and views

| Source | What it shows | Views |
| --- | --- | --- |
| `draw` | `@strudel/draw` canvas frames | `pianoroll`, `punchcard`, `wordfall`, `spiral`, `pitchwheel`, `scope` |
| `hydra` | Hydra/WebGL shader frames | single Hydra view |
| `native` | Pattern events drawn with highlights/extmarks | `steps` (default), `pianoroll`, `spiral` |
| `all` | Shorthand selecting the configured sources | — |

```vim
:StrdlVisual                 " all configured sources, default layout
:StrdlVisual native          " source shorthand
:StrdlVisual draw float      " source + layout
:StrdlVisualStop             " stop all
:StrdlVisualStop draw        " stop one source
```

Layouts are `float`, `split`, `buffer`, `focus`, and `inline`. The `focus`
layout gives the visual window focus while keyboard return to the composition
buffer stays a normal Neovim window command. `<leader>sv` toggles visual
output. Capture pauses when a managed window is hidden and
`visual.image.pause_when_hidden = true` (the default).

### 8.2.1 Inline visuals

Inline is now the default: `:StrdlVisual` renders a text pattern widget as
**virtual lines below the code line that was evaluated**, without opening a
visual window, split, or new buffer. Evaluation also posts the inline widget
by default (`visual.eval_inline = true`). Evaluation also starts the native
event stream needed for playback-driven frames, with a bounded local clock as a
fallback when no events arrive, so animation works without running
`:StrdlVisual` first. Each detected widget call in the
evaluated code produces one bounded, code-derived text widget anchored below
the line that created it. Only Strudel's six REPL graphics methods are
recognized: `_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, and
`_spectrum`, used as chained calls such as `note("c4 e4")._pianoroll()`.
`.color()`, plain patterns, and other methods render no inline graphic. While a
set plays, the inline widget animates: the playhead marker advances, sounding
steps highlight, and the cycle readout updates. `_pitchwheel` shows an active
pitch-class ring and `_spiral` a quantized rotating grid; `_scope` and
`_spectrum` show coarse analyser text and fall back to a flat/empty display
without analyser data. Both sweeps freeze under
`visual.accessible.reduce_motion`. Pass
`:StrdlVisual native float`
(or set `visual.layout = 'float'`) for a window; an explicitly requested image
source still gets one. This is **not** web-REPL parity: widget options,
playhead, color mapping, and per-event active-step highlighting remain target
behavior (ADR-0033) implemented incrementally by R-40–R-44. No pixel or
canvas/WebGL fidelity is promised.

To check this interactively from a checkout, run `make visual-session`; it opens
an isolated Neovim instance with an inline native visual already active. The
procedure and expected observations are in
[`LOCAL_DEVELOPMENT.md`](LOCAL_DEVELOPMENT.md#visual-session). This is a manual
opt-in check, not part of `make verify`.

The anchor is taken from the most recent `StrdlEvalPre` event, so evaluating a
single line with `<leader>se` places the widget directly beneath that line. You
can also pass an explicit `bufnr` and `source_range` through the Lua API:

```lua
require('strdl').visual.show({
  source = 'native',
  layout = 'inline',
  bufnr = vim.api.nvim_get_current_buf(),
  source_range = { start_row = 3, end_row = 3 },
})
```

`visual.inline.max_lines` (default `18`, enough for the 16-row native grid plus
its header) caps the widget height and
`visual.inline.show_header` (default `true`) controls the one-line header.
Only the `native` source can be rendered inline: PNG frames from `draw` and
`hydra` cannot be painted inside Neovim virtual lines, so an inline request for
those sources is rejected with `inline_source_unsupported`. Continue to use a
window layout for PNG frames, or `:StrdlVisualSnapshot` to save one locally.
The widget is anchored to the **last line of the evaluated range** (the line
holding the generating expression for a whole-buffer eval), and is refreshed on
`StrdlEvalPost` from the evaluated mini-notation string, so it appears
immediately and does not depend on helper frame/event delivery. Live
`pattern_events` then replace it with the running pattern grid and update its
cycle header over time. The source buffer is never modified; only a dedicated
extmark namespace is updated, and it is cleared on `:StrdlVisualStop`, quit,
disconnect, and `VimLeavePre`.

### 8.2 Image backends

Detection is feature-based, in this order:

1. `vim.ui.img` (Neovim 0.13+, experimental PNG/Kitty support)
2. `image.nvim`
3. `ueberzugpp`
4. ANSI half-block/Braille via `chafa` or `viu`
5. Built-in ASCII fallback

Set `visual.image.backend` explicitly to `'vim.ui.img'`, `'image.nvim'`,
`'ueberzugpp'`, `'ansi'`, `'ascii'`, or `false` to override detection. An
explicit override that fails reports a diagnostic instead of silently falling
back. The native visualizer needs no image protocol at all, so it always works.

Hydra requires WebGL. A capture failure is isolated: audio, evaluation, and the
native visualizer keep working.

### 8.3 Snapshot, summary, and accessibility

- `:StrdlVisualSnapshot [path]` / `strdl.visual.snapshot({ path = ... })`
  writes a local PNG from the helper's `visual.snapshot` or, failing that, the
  most recent buffered `draw`/`hydra` frame. Native has no image snapshot.
- `:StrdlVisualSummary` / `strdl.visual.summary()` prints a textual event
  summary; it is the text equivalent for native visuals.
- `strdl.visual.status({ source = 'all' })` reports source, layout, backend,
  and visibility. `strdl.visual.visibility({ source, visible, window, session })`
  sends the visibility state for a managed window.

Accessibility options under `visual.accessible`:

| Option | Default | Effect |
| --- | --- | --- |
| `palette` | `'default'` | `'colorblind'` selects the colorblind native highlight group |
| `no_color` | `false` | Remove native highlight attributes |
| `reduce_motion` | `false` | Freeze the spiral radius between cycles |
| `ascii_only` | `false` | Map non-ASCII glyphs to ASCII |
| `event_summary` | `false` | Emit structured `StrdlLog` event summaries |

Frames are bounded and rate-limited. Malformed frames are discarded as
`frame_invalid`, oversize frames (over `visual.image.max_frame_bytes`) as
`frame_oversize`; frames are never truncated. When the renderer falls behind,
older queued frames are dropped so the newest wins.

---

## 9. Snippets, samples, and project workspaces

### 9.1 Snippets

Snippets are discovered from `snippets.dirs` plus directories registered with
`strdl.snippets.register_dirs(dirs)`. Only `.strudel` and `.strdl` files are
listed, sorted by path, with stable `snippet:<workspace-relative-path>` ids.
Optional metadata is read from `// @strdl title: ...`, `// @strdl tags: ...`,
and `// @strdl description: ...` comments (`-- @strdl` is accepted as a
compatibility alias). Unreadable or malformed files produce non-fatal notices.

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

### 9.2 Local samples

Local samples are found recursively under `workspace.sample_root` (default
`samples`, relative to the project root) with stable
`sample:<workspace-relative-path>` ids. Browse them with `:StrdlSamples
[filter]`, `strdl.samples('local:', opts)`, or `:Telescope strdl samples`.
`strdl.samples_available(opts)` lists entries programmatically. There is no
remote fetch and no auto-evaluation on pick.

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

---

## 10. Capture, export, and external I/O

All exports are explicit, local-only, and disabled by default. Enable them
individually under `runtime.io.export` (`wav`, `png`, `events`) and choose a
directory with `runtime.io.export.dir` (default `.strdl/export`). Client and
helper both reject paths outside that directory with `path_outside_export_dir`.
Omitting a path writes a default filename in the export directory.

| Command | Lua API | Result |
| --- | --- | --- |
| `:StrdlExportWav [path]` | `strdl.export_wav({ path?, session? }, cb)` | Render the active pattern to WAV and reinitialize audio afterward |
| `:StrdlExportPng [path]` | `strdl.export_png({ path?, source?, window? }, cb)` | Helper-side PNG snapshot for `draw`/`hydra` |
| `:StrdlExportEvents [path]` | `strdl.export_events({ path?, session? }, cb)` | Redacted structured events as JSONL |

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

Validated audio knobs — `runtime.audio.max_polyphony` (16),
`multi_channel_orbits` (`false`), `audio_device_name` (`false`), and
`disable_worklets` (`false`) — are forwarded in `hello`/`connect` and applied
only when the handshake reports `@strudel/web` 1.3.0 or newer. Older or
unresolvable versions leave the engine configuration unchanged and emit an
`audio_knobs_ignored` warning. `custom` and `noop` providers ignore them safely.

---

## 11. Configuration

Call `require('strdl').setup(opts)` once during startup, or pass `opts` through
your plugin manager. `config_version = 1` is the current root schema; omitting
it defaults to `1` with a non-modal notice, and an unsupported version is
rejected before any subsystem starts. Migration of legacy keys is in-memory
and data-only; user files are never rewritten.

A useful starting point (a subset of the full schema):

```lua
require('strdl').setup({
  config_version = 1,

  lsp = {
    enable = true,
    cmd = { 'strudel-lsp-server' },
    pin = '1.4.0',
    settings = {
      strudelLsp = {
        diagnostics = { enabled = true, severity = {} },
        inlayHints = { enabled = false },
      },
    },
  },

  parser = { pin = '2.1.1', auto_install = false },

  runtime = {
    enable = true,
    provider = 'headless', -- 'headless' | 'custom' | 'noop'
    engine = { mode = 'hidden', autoplay_gesture = false },
    reconnect = true,
    eval = {
      fragment_context = 'definitions',
      auto_eval_mode = 'refresh_only',
      in_flight = 'latest',
    },
    io = {
      export = { dir = '.strdl/export', wav = false, png = false, events = false },
    },
  },

  visual = {
    layout = 'float',
    image = { backend = 'auto', fps = 15, pause_when_hidden = true },
    native = { style = 'steps' },
    accessible = {
      palette = 'default',
      no_color = false,
      reduce_motion = false,
      ascii_only = false,
      event_summary = false,
    },
  },

  snippets = { dirs = {}, trust_external = 'warn' },
  workspace = { sample_root = 'samples', store_state = true },
  session = { persist = false },
  keymaps = { enable = true, textobjects = false },
  ui = { statusline = true, eval_marks = true, logs = 'quickfix' },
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
- `visual.layout` accepts `float`, `split`, `buffer`, or `focus`;
  `visual.native.style` accepts `steps`, `pianoroll`, or `spiral`.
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
| `:StrdlInfo` | Show buffer, parser, LSP, runtime, and visual state |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `node`, `line`, `selection`, or `buffer` |
| `:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` | Playback control |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Tempo and mute |
| `:StrdlStart` / `:StrdlQuit` / `:StrdlConnect` / `:StrdlDisconnect` | Session lifecycle |
| `:StrdlEnableAudio` | Grant per-session audio consent |
| `:StrdlVisual [source] [layout]` / `:StrdlVisualStop [source]` | Visual streams |
| `:StrdlVisualSummary` / `:StrdlVisualSnapshot [path]` | Text summary / PNG snapshot |
| `:StrdlExportWav [path]` / `:StrdlExportPng [path]` / `:StrdlExportEvents [path]` | Local exports |
| `:StrdlConfigureOsc on\|off [host] [port]` / `:StrdlConfigureMidi on\|off` | External I/O opt-ins |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Pickers |
| `:Telescope strdl snippets` / `:Telescope strdl samples` | Telescope pickers (when installed) |
| `:StrdlToggleAutoEval` / `:StrdlHistory` / `:StrdlLogs` | Eval feedback and history |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Diagnostic display |
| `:StrdlRestartLsp` / `:StrdlHealth` | LSP maintenance and health |
| `:StrdlPerf` | Advisory budgets, counters, and queue depths |
| `:StrdlTutorial` | Offline quick-start lessons |
| `:StrdlBootstrap` | Opt-in install of pinned LSP and parser |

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
| Normal | `<leader>sv` | Toggle visuals |
| Normal | `<leader>sn` | Browse snippets |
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
optional `ic`/`ac` comment text objects. Neovim's built-in `gd`, `grr`, and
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

strdl.visual.show({ source = 'native', layout = 'float' })
strdl.visual.stop({ source = 'all' })
strdl.visual.status({ source = 'all' })
strdl.visual.summary({})
strdl.visual.snapshot({ path = nil, source = 'draw' })
strdl.visual.visibility({ source, visible, window, session })

strdl.snippets.pick({ filter = nil })
strdl.snippets.available()
strdl.snippets.register_dirs(dirs)
strdl.samples('local:', { filter = nil })
strdl.samples_available({})
strdl.workspace.reload(); strdl.workspace.state()
strdl.workspace.accept_external(path) -- alias: strdl.workspace.trust(path)

strdl.export_wav({ path = nil, session = nil }, cb)
strdl.export_png({ path = nil, source = 'draw', window = nil }, cb)
strdl.export_events({ path = nil, session = nil }, cb)
strdl.configure_osc({ enable = false, host = '127.0.0.1', port = 8080 })
strdl.configure_midi({ enable = false })

strdl.logs(); strdl.history(); strdl.info(); strdl.status()
strdl.perf(); strdl.health(); strdl.health_report()
strdl.restart_lsp(); strdl.diagnostics('toggle')
strdl.toggle_auto_eval(); strdl.auto_eval_enabled(); strdl.muted()
strdl.tutorial(); strdl.dashboard(); strdl.bootstrap()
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

`visual_frame`, `pattern_events`, `visual_status`, and `visual_visibility` are
delivered through provider callbacks, not extra user autocommands.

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
| Highlighting looks wrong | Use `:Inspect` / `:InspectTree`; check parser ABI and active queries |
| Evaluation refused for valid-looking code | Known grammar gaps; `runtime.safety.require_parse_ok` is `true` by default |
| Auto-eval changed playback | `auto_eval_mode` defaults to `refresh_only`; it cannot start a set |
| A fragment wiped named `$:` patterns | Fragments use `should_hush = false`; an unsafe fragment falls back to buffer eval |
| Hydra is blank but audio works | Hydra needs WebGL; use the native source, check capabilities in health |
| Images do not appear | Check the selected backend and terminal graphics support |
| Visual window stays open after disconnect | `:StrdlDisconnect` detaches; use `:StrdlVisualStop` or `:StrdlQuit` |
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
make visual-session             # isolated interactive visual check (inline + draw)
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
session, run `:StrdlEnableAudio` for sound, then `:StrdlEval`, `:StrdlVisual
hydra`, and `:StrdlVisual draw`. If the runtime failed to start, the session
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
- **Source** — visual selector: `draw`, `hydra`, `native`, or `all`.
- **Steps** — canonical name of the grid-style native view; older planning
  documents used a different hyphenated name.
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
- **Snapshot / summary** — local PNG from the helper or a buffered draw/hydra
  frame / textual description of active visuals. Native uses the summary.
- **Trust warning** — non-modal warning before a project supplies paths outside
  configured snippet/sample roots.

---

## 16. Other documentation

- [README](../README.md) — overview, quick start, and command summary
- [Vim help reference](../doc/strdl.txt) — authoritative in-editor reference
- [Product and technical specification](../SPEC.md) — requirements and locked decisions
- [Plugin skeleton and interface contracts](PLUGIN_SKELETON.md) — config schema, API, protocol
- [Implementation plan](IMPLEMENTATION_PLAN.md) — completed work-package record
- [Roadmap](ROADMAP.md) — future improvements and deferred work
- [Test and CI plan](TEST_PLAN.md) — test architecture and gating policy
- [Release notes and checklist](RELEASE.md) — release gates and compatibility
- [Local development](LOCAL_DEVELOPMENT.md) — portable development setup
- [Architecture decision records](adr/README.md) — design decisions and rationale
- [Changelog](../CHANGELOG.md) — user-visible changes
- [Contributor and agent rules](../AGENTS.md) — repository workflow
