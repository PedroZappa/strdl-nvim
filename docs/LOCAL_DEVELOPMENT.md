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

```sh
:StrdlBootstrap     # in Neovim; confirms before doing any work
make bootstrap      # same flow from a shell, non-interactive
```

It installs the pinned LSP into `stdpath('data')/strdl/npm` and builds the
pinned parser; later sessions find the server automatically. Nothing is
installed during `setup()`. If you prefer to install manually, the commands
below are what the script prints:

```sh
npm install --global strudel-lsp-server@1.2.1   # version read from config.lua
```

- Node `^24 || ^26` and npm `>=11 <12`, matching the server's declared engines.
- `tree-sitter` CLI >= 0.25, plus `npm` and `tar`, for the opt-in parser build.
  Alternatively run `make parser-install`, which is never part of `check` or
  `verify`.

No visible browser is required: the helper owns a hidden Chromium instance.

## 1. `strudel-lsp-server`

The generated config uses the default `lsp.cmd = { 'strudel-lsp-server' }` from
`PATH`; no local checkout path is emitted. Health resolves that executable and
reads its version from package metadata rather than running `--version`, which
the server does not implement.

Published `1.2.1` is a documentation-only patch over `1.2.0`: formatter-backed
formatting and parser `2.1.0` were added in `1.2.0`, but no capability,
configuration key, or diagnostic code changed. The plugin keeps its conservative
capability gating and three-key settings payload.

## 2. `tree-sitter-strdl`

`lua/strdl/ts.lua` finds `parser/strudel.so` on `runtimepath` or at
`<stdpath('data')>/strdl/parser/strudel.so`. With `parser.auto_install = true`,
a missing parser is built from the pinned npm package on first setup; the build
writes a `strudel.version` file so `:checkhealth strdl` can verify the pin
(`2.1.0`, ABI 15). Without `auto_install`, use `make parser-install`.

The shipped `highlights.scm` is the official `2.1.0` query with a local
`@function.method` priority tweak, so mini-notation captures are available.
`locals.scm` is byte-identical upstream. Upgrading the parser later requires
matching queries and a new decision record.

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
printf '2.1.0\n' > "$data_parser/strudel.version"
```

A version mismatch warning then means the local artifact differs from the pin,
not that the pin should be changed casually. See ADR-0022 for the pin upgrade.

## Verification

```sh
make dev-config     # inspect the generated portable config
make verify         # Lua syntax, headless specs, health report
```

`make verify` uses the pinned defaults and must pass before and after any
dev-only change. Opt-in real-engine and real-LSP checks stay outside the gate.
