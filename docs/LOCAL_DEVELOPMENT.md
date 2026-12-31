# Development setup with published npm packages

`scripts/local-dev.sh` generates a **portable** standalone Neovim init file. It
uses only published npm packages and reads `lsp.pin` / `parser.pin` from
`lua/strdl/config.lua`, so it produces the same result on a fresh machine with
no sibling checkouts. The script does not install, build, download, or inspect
anything.

```sh
make dev-config                                      # print it
sh scripts/local-dev.sh --output /tmp/strdl-dev.lua   # or write it
nvim -u /tmp/strdl-dev.lua
```

The generated file prepends this plugin to `runtimepath`, sets
`vim.g.loaded_strdl` so `plugin/strdl.lua` does not set up with defaults first,
and enables `parser.auto_install` so the pinned parser is built on first use.
Use it only as a `-u` init file, not as a fragment in a normal user config.

## Prerequisites on a new machine

The fastest path is the explicit bootstrap (ADR-0023):

```vim
:StrdlBootstrap     " in Neovim; confirms before doing any work
```

```sh
make bootstrap      # same flow from a shell, non-interactive
```

It installs the pinned LSP into `stdpath('data')/strdl/npm`, builds the pinned
parser, and installs hidden-runtime helper dependencies when the plugin
directory is writable; later sessions find the server automatically. Nothing is
installed during `setup()`. If you prefer to install manually, the commands
below are what the script prints:

```sh
npm install --global strudel-lsp-server@1.9.4   # version read from config.lua
```

- Node `^24 || ^26` and npm `>=11 <12`, matching the server's declared engines.
- `tree-sitter` CLI >= 0.25, plus `npm` and `tar`, for the opt-in parser build.
  Alternatively run `make parser-install`, which is never part of `check` or
  `verify`.

No visible browser is required: the helper owns a hidden Chromium instance.

### Dev-only tools

TypeScript and `@types/node` are pinned `devDependencies` of `runtime-helper`
and locked in `runtime-helper/package-lock.json`. `make install-dev-deps`
installs them from the lockfile and then provisions the pinned ShellCheck
binary:

```sh
make install-dev-deps   # npm ci --ignore-scripts --omit=optional + pinned ShellCheck
make types-check        # tsc via jsconfig.json
make shell-check        # cached ShellCheck 0.12.0, warning severity
```

`install-dev-deps` is opt-in and installs npm tools with no lifecycle scripts.
`runtime-helper/install-shellcheck.mjs` downloads one pinned official release
asset, verifies its SHA-256, caches the binary in the gitignored
`runtime-helper/.tools/` and checks its version, so linting performs no
download and needs no system-wide ShellCheck
([ADR-0055](adr/0055-pinned-shellcheck-dev-dependency.md)). The install prunes
optional runtime packages; run `make install-runtime` afterwards if you also
need the helper's vendored browser assets for interactive sessions.

## 1. `strudel-lsp-server`

The generated config uses the default `lsp.cmd = { 'strudel-lsp-server' }` from
`PATH`; no local checkout path is emitted. Health resolves that executable and
reads its version from package metadata rather than running `--version`, which
the server does not implement.

The pinned server is `1.9.4` (ADR-0085); it bundles
`tree-sitter-strudel@3.0.2` and `strudel-formatter@0.3.1`, closing the former
`%`, `??`, `&&`, `||`, `?.` and non-ASCII identifier parser gaps. The
conservative v1 capability matrix and three-key settings payload remain
unchanged. Earlier pin decisions are recorded in
[`adr/README.md`](adr/README.md).

## 2. `tree-sitter-strdl`

`lua/strdl/ts.lua` finds `parser/strudel.so` on `runtimepath` or at
`<stdpath('data')>/strdl/parser/strudel.so`. With `parser.auto_install = true`,
a missing parser is built from the pinned npm package on first setup; the build
writes a `strudel.version` file so `:checkhealth strdl` can verify the pin
(`3.0.2`, ABI 15). Without `auto_install`, use `make parser-install`.

The shipped `highlights.scm` reflects the official `3.0.2` query; upstream now
captures
only the method's property identifier with the explicit priority, which replaced
the earlier local `@function.method` tweak. Mini-notation captures remain
available and `locals.scm` is byte-identical upstream. Upgrading the parser
later requires matching official queries and a new decision record.

## 3. `strudel-formatter`

There is no direct plugin integration. The formatter is a library with no CLI
and no LSP server; it is installed transitively by `strudel-lsp-server` and
called from `textDocument/formatting` / `textDocument/rangeFormatting`.

## 4. `strudel-atlas`

Atlas has no npm package and no plugin integration. It may be explored locally
from a Rust checkout via
`atlas --root <checkout> --format compact export --format compact-json`, but its
data is never vendored here: the checkout has no LICENSE file or `license`
field, so redistribution rights are unresolved. Hover and completion continue
to come from the LSP.

## Optional: sibling checkouts

Contributors who deliberately work from the parent-directory checkouts can
override manually; the portable script does not generate these paths:

```lua
require('strdl').setup({
  config_version = 1,
  lsp = { cmd = { 'node', '/absolute/path/to/strudel-lsp-server/dist/src/server.js' } },
})
```

For a local parser, symlink its built library into the data directory and keep
the real version in the adjacent version file:

```sh
data_parser="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/strdl/parser"
mkdir -p "$data_parser"
ln -sfn /absolute/path/to/tree-sitter-strdl/libtree-sitter-strudel.so \
  "$data_parser/strudel.so"
printf '3.0.2\n' > "$data_parser/strudel.version"
```

A version mismatch warning then means the local artifact differs from the pin,
not that the pin should be changed casually. Both pins were last upgraded
for the parser in ADR-0084 and for the LSP in ADR-0081; see
[`adr/README.md`](adr/README.md) for the decision history.

## 5. Dev checkout inside your own Neovim config

When the published plugin is installed by a plugin manager, run

```sh
make dev-nvim                       # add files: NVIM_ARGS='pattern.strudel'
```

This starts Neovim with the normal user config and replaces the published
`strdl.nvim` with this checkout. No config file, data file, or plugin-manager
spec is changed; extra arguments are forwarded to Neovim.

`scripts/nvim-dev.sh` uses `--cmd` to preload this checkout's Lua modules into
`package.preload` before the user config loads and sets `vim.g.loaded_strdl` so
the published `plugin/strdl.lua` cannot set up with defaults first. Preloading
beats plugin-manager Lua loaders that otherwise resolve `strdl.*` submodules
from the installed copy while `mixer.lua` falls through to this checkout. The
user's own plugin manager still calls `setup()` with its configured options, but
on the cached dev module. It also restores the checkout on `runtimepath` at
`VimEnter`, because managers such as lazy.nvim reset `runtimepath` during their
setup; that keeps `ftplugin`, `ftdetect`, and query lookups on the dev checkout
too.

Unlike `make dev-session`, this mode keeps all user plugins, mappings, and
options. It does not install or build anything and does not start the runtime.

## 6. Controlled dev session and Hydra assets

For an interactive check of the real hidden engine, use the opt-in runtime
install and the isolated session target:

```sh
make install-runtime   # npm ci --prefix runtime-helper + make vendor-strudel
make dev-session       # isolated Neovim with a local Hydra/draw demo
make visual-session    # isolated Neovim with inline/draw visuals already active
```

`install-runtime` is the discoverable name for the helper dependency install:
it uses `runtime-helper/package-lock.json` and re-vendors `web`, `repl`, `draw`,
`hydra`, and `hydra-synth` into `runtime-helper/public/vendor/`. Hydra assets
are therefore local and need no network fetch at runtime. It is equivalent to
`make helper-refresh` and, like `make bootstrap`, is never run from `setup()` or
the required gate.

`dev-session` delegates to `scripts/dev-session.sh`, which:

- isolates `XDG_CONFIG_HOME` so user plugins and mappings cannot affect the
  result, while leaving the data directory available for bootstrapped LSP and
  parser artifacts;
- verifies that Node, Neovim, the helper dependencies, and the vendored Hydra
  assets are present, and prints `make install-runtime` if they are not;
- opens `examples/visual-demo.strudel` as a startup file argument, so filetype
  detection, the `ftplugin` that starts Tree-sitter, and LSP attach all run
  normally; it then prints the commands to try (`:StrdlStart`,
  `:StrdlEnableAudio`, `:StrdlEval`, `:checkhealth strdl`).

The session warns at startup if no `strudel-lsp-server` binary is found, prints
a message when `strudel_lsp` attaches, exports `CHROMIUM_PATH` when a system
Chromium is available, and starts the hidden runtime automatically. It reports
a runtime startup failure instead of leaving evaluation silently unavailable.
In the dev session, audio still requires an explicit `:StrdlEnableAudio` in each
session; the visual/parity sessions grant it by default. To verify editing
layers
from inside Neovim, run:

```vim
:checkhealth strdl
:lua print(vim.bo.filetype)
:lua print(vim.inspect(vim.lsp.get_clients()))
:lua print(vim.inspect(vim.treesitter.highlighter.active))
```

`vim.bo.filetype` should be `strudel`, the client list should include
`strudel_lsp`, and the highlighter table should contain the current buffer.
Hover is `K` (with `<leader>sh` kept as an alias).

Go-to-definition resolves declarations that exist in workspace files and
imports. It cannot follow `initHydra`: that global is injected by the bundled
helper page at runtime, and the LSP has no Hydra source in its index. Open the
vendored files directly instead:
`runtime-helper/public/vendor/@strudel/hydra/dist/index.mjs`,
`runtime-helper/public/vendor/hydra-synth/dist/hydra-synth.js`, and the import
map in `runtime-helper/public/index.html`.

Completion is method-oriented: the server advertises only `.` as a trigger
character, so the built-in popup opens after typing a dot (for example
`note("bd sd").`). There is no `nvim-cmp` /`blink` in the isolated session, so
typing a partial word alone will not open a menu. Use `<C-x><C-o>` for omnifunc
completion anywhere, or `<C-space>` (mapped by the dev session) to trigger it
explicitly, then `<C-y>` to accept an item.

It never installs or builds anything itself. Extra arguments are passed to
Neovim, so `make dev-session` can be followed by flags after `--` through the
script when needed. Real browser, audio, and graphics behavior still depends on
the local Chromium and terminal; the deterministic gate does not cover it.

### Visual session

`make visual-session` delegates to `scripts/visual-session.sh`. It uses the same
isolated config and prerequisite checks as `dev-session`, opens
`examples/visual-demo.strudel`, starts the hidden runtime, and evaluates the
demo at startup. Visuals are image-only inline: the hidden page renders a real
`@strudel/draw` canvas frame and `vim.ui.img` places the PNG below its graphics
call. There is no `visual.layout`, native text grid, or visual window, and this
script never installs, builds, or fetches anything. Audio consent is granted by
default, so `:StrdlEval` starts a set without a separate grant; set
`STRDL_VISUAL_AUDIO=0` to opt out. The opening evaluation is refresh-only, so a
baseline frame appears before any set plays. Set `STRDL_VISUAL_FILE` to open
another `.strudel` buffer; `make visual-matrix` runs the exhaustive
widget-combination wizard described in [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md).

The demo uses `note("<0 2 1 3 2>*2")`, `s("bd sd hh*2 cp")`, `.euclid(5, 8)`,
`.color("cyan magenta")`, and a final
`stack(...).gain(0.001)._pianoroll({ labels: 1, ... })` so mini-notation,
transformation, color, and the inline canvas path are exercised together.
Those feeds produce helper `pattern_events`; the six REPL graphics calls and
the plugin-specific `_animate` are the only visual triggers
([`USER_MANUAL.md`](USER_MANUAL.md) §8).

What to check in the session:

1. At startup an inline PNG appears below the `_pianoroll` line. No split,
   visual window, or text fallback appears and the source buffer is unchanged.
2. `:checkhealth strdl` reports `vim.ui.img` support. Without `vim.ui.img`, one
   non-modal notice is shown, zero visuals are drawn, and audio is unaffected.
3. Audio is already granted; run `:StrdlEval` to start a set. Scope/spectrum
   frames need a playing set for real analyser data.
4. `:StrdlQuit` clears inline images. `:StrdlVisual off` also clears them and
   returns to audio-only evaluation; the retired `:StrdlVisualStop`,
   `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` commands only print
   image-only guidance.

As with `dev-session`, extra Neovim arguments can be passed after `--`, and a
missing Chromium is reported without any install attempt. This is a manual,
opt-in check: it is not called by `tests/run.sh`, `make check`, or
`make verify`.
The earlier virtual-line/native-renderer workflow was retired by
[ADR-0041](adr/0041-image-only-inline-visuals.md); its event/geometry
calculations survive as the renderer-free core under
[ADR-0042](adr/0042-layered-visualization-engine.md).

### Ex command history in controlled sessions

The dev, visual and sidebar sessions share one local shada file at
`${XDG_STATE_HOME:-$HOME/.local/state}/strdl-nvim/wizard-shada`, so pressing
`<Up>` at Neovim's command line recalls Ex commands typed in earlier wizard
cases and runs (for example `:StrdlEval`). Each generated init sets
`vim.opt.shada` to `'0,<0,/0,@0,f0,:100,s10`: up to 100 command lines are kept,
while registers, search patterns, input-line history, marks, global variables
and the buffer list are not. The operator's own viminfo is never read, so the
isolated config stays isolated. Set `STRDL_SESSION_SHADA=NONE` to keep the
previous `-i NONE` behavior, or set it to another path to use a different file.
Concurrent sessions can overwrite each other's history on exit; this is a
manual convenience, not durable test state.

## Verification

```sh
make dev-config     # inspect the generated portable config
make verify         # Lua syntax, headless specs, health report
```

`make verify` uses the pinned defaults and must pass before and after any
dev-only change. Opt-in real-engine and real-LSP checks stay outside the gate.
