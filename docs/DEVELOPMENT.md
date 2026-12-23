# Development and testing — `strdl.nvim`

This page owns the contributor workflow: running tests, checking the build,
installing tooling from a source checkout, and the opt-in interactive checks.
For usage, start at the [README](../README.md); for the configuration schema and
interfaces, see [PLUGIN_SKELETON.md](PLUGIN_SKELETON.md).

## Sources of truth

The single ownership table is in [AGENTS.md](../AGENTS.md#2-sources-of-truth);
this page links to those owners rather than repeating them. For a map of current
docs, opt-in manuals and historical plans, see [docs/README.md](README.md).

## Developer entry point

The [`Makefile`](../Makefile) is the canonical entry point; run `make help` for
the full target list.

```sh
make test                          # all deterministic specs via tests/run.sh
make test-layer LAYER=picker       # one named layer
make syntax                        # parse every Lua file
make install-dev-deps              # opt-in: pinned dev tools incl. ShellCheck
make shell-check                   # lint tracked shell scripts with pinned ShellCheck
make docs-check                    # in-code documentation coverage
make md-width-check                # prose in tracked .md files is <= 80 columns
make types-check                   # type-check non-vendored JavaScript
make check                         # syntax, tests, docs, type, width, whitespace
make verify                        # check plus a structured :checkhealth strdl report
make health                        # health report alone
make docs-tags                     # generate doc/tags locally
make dev-config                    # portable dev config using published npm packages
make install-runtime               # opt-in helper deps + vendored Strudel/Hydra assets
make dev-session                   # isolated interactive Neovim feature check
make dev-nvim                      # your config, but this checkout's strdl.nvim
make bootstrap                     # opt-in LSP + parser install into the data directory
make parser-install                # explicit opt-in parser download/build
make helper-refresh                # opt-in helper reinstall + re-vendor assets
make perf-advisory                 # local advisory timing (never a CI gate)
make perf-scale                    # scale hot-path benchmarks (never a CI gate)
make wizard                        # choose an opt-in interactive wizard
make wizard WIZARD=extmarks-wizard # launch one wizard directly
make real-check                    # choose an opt-in real-engine check
make real-check CHECK=io-fake-peers # launch one real check directly
```

`make install-runtime` installs the helper dependencies from the lockfile and
re-vendors the local Strudel/Hydra bundles; it is equivalent to
`make helper-refresh` with a clearer name. Run it once before
`make dev-session`,
which starts Neovim with an isolated config directory, the plugin loaded, and a
local Hydra/draw demo pattern. It exports `CHROMIUM_PATH` when a system browser
is found, starts the hidden runtime automatically, and checks prerequisites but
never installs anything itself. Run `:StrdlEnableAudio` for sound, then
`:StrdlEval`.

`make bootstrap` is the non-interactive shell equivalent of `:StrdlBootstrap`;
neither installs anything from `setup()` or from the required test gate.
An existing ABI 15 parser is detected automatically. To build the pinned parser
manually, set `parser.auto_install = true`, call
`require('strdl.ts').install()`,
or run `make parser-install`. `make install-runtime` runs
`npm ci --prefix runtime-helper` and `make vendor-strudel` for you; helper and
`@strudel` versions are pinned in `runtime-helper/package-lock.json`, and local
ESM bundles with their licenses live under
`runtime-helper/public/vendor/@strudel/`.

`make install-dev-deps` installs only dev tooling with
`npm ci --ignore-scripts --omit=optional`. That command replaces
`runtime-helper/node_modules`, so it removes `playwright-core` and the optional
Strudel packages. Re-run `make install-runtime` after it before using the
hidden runtime.

`make docs-check` enforces typed LDoc/LuaLS `---` blocks and typed JSDoc blocks
on every non-vendored `.lua`, `.js` and `.mjs` file; see
[DOCUMENTATION_STYLE.md](DOCUMENTATION_STYLE.md). `make md-width-check` keeps
prose within 80 columns, and `make types-check` runs strict `checkJs`; all three
are part of `make check` / `make verify`.

`make types-check` uses `jsconfig.json` with strict `checkJs`. Its `paths`
mapping points bare `events` and `string_decoder` at their `@types/node`
declarations: a full `npm ci --prefix runtime-helper` installs browserify
shims for those Node built-ins, which would otherwise shadow the declarations
and produce errors inside `node_modules`. The mapping restores correct
resolution without disabling any check, so a full runtime install does not
break the deterministic gate.

Run `node scripts/md-width.mjs --fix` to reflow Markdown prose; tables, fenced
code blocks and unbreakable single tokens are exempt, and headings are edited by
hand.

## Test layers and gating

Named layers are `all`, `unit`, `lsp`, `runtime`, `visual`, `visualization`,
`picker`, `observability`, `workspace`, `io`, `ux`, and `session`; the
`integration` layer is opt-in. `tests/run.sh` and `make test` are the
authoritative test entry points. Gating tests are deterministic and local:
no real browser, visible window, real LSP server, real Telescope, network
access, or telemetry.
`make parser-install` is explicitly opt-in because it may download and build a
parser; it is never part of `check` or `verify`.

`STRDL_HELPER_TESTS` filters helper suites for direct
`node tests/helper/run.mjs` calls. `tests/run.sh` clears it on entry so a full
run cannot be narrowed by an ambient value; the `observability` and `io` layers
set it themselves.

## Opt-in interactive checks

`make wizard` opens a numbered picker for the opt-in interactive wizards —
`sidebar-manual`, `visual-matrix`, `scaffold-wizard`,
`source-highlight-wizard`, `mcp-manual`, `label-eval-manual`,
`completion-wizard`, `full-window-wizard`, the widget
parity walks, and other `docs/*_MANUAL.md` procedures. `scripts/menu.mjs` owns
the catalog, and hidden Make aliases keep documented names such as
`make sidebar-manual` working. Wizards are operator checks owned by
[TEST_PLAN.md](TEST_PLAN.md) and their procedure docs; they record human
verdicts locally and never gate CI.

`make real-check` provides a numbered picker for the opt-in real-engine and
auxiliary matrix checks in `scripts/menu.mjs` (including `real-audio-consent`,
`io-fake-peers` and `real-scaffold`), which never run in the required gate.
Set `CHECK=<id>` to launch one directly; hidden Make aliases keep names such as
`make real-scaffold` working. `make real-scaffold` evaluates the committed
scaffold fixture in the hidden engine and checks that it produces pattern
events with no evaluation error. Direct scripts under `tests/integration/`
also use opt-in environment flags (`STRDL_REAL_ENGINE`, `STRDL_REAL_LSP`,
`STRDL_REAL_TELESCOPE`, `STRDL_ABI_CHECK`) outside the required gate.
Pixel-level visual correctness lives in these checks; the deterministic gate
does not verify real frames or terminal rendering.

## Continuous integration

Required CI installs pinned dev tools with `make install-dev-deps` (including
ShellCheck 0.12.0 from a pinned release URL) and lints shell scripts with
`make shell-check` on both Linux and macOS; both targets stay outside
`make check` and `make verify`.
Required CI runs `node scripts/ci-make.mjs verify` on Linux and macOS with
Neovim 0.11 and stable using Node 24; nightly Neovim, Node 26, and Windows are
advisory. The wrapper sets `NO_COLOR=1` in Node's environment instead of using
shell-specific env-assignment syntax, so the same command works in PowerShell.
Test output is colorized by default; set `NO_COLOR=1` or `STRDL_NO_COLOR=1` to
disable ANSI color.

## Before you commit

- Run `NO_COLOR=1 make verify`; keep typed doc blocks and 80-column Markdown
  prose clean (`make docs-check`, `make md-width-check`, `make types-check`).
- Every Git command that modifies repository state needs explicit per-command
  approval ([AGENTS.md](../AGENTS.md#9-agent-safety-and-git-permissions));
  no automatic push or tag.
- Integration happens on `dev` and releases are cut from `main`
  ([VERSIONING.md](VERSIONING.md), [RELEASE.md](RELEASE.md)).
