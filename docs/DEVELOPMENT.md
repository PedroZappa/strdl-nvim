# Development and testing — `strdl.nvim`

This page owns the contributor workflow: running tests, checking the build,
installing tooling from a source checkout, and the opt-in interactive checks.
For usage, start at the [README](../README.md); for the configuration schema and
interfaces, see [PLUGIN_SKELETON.md](PLUGIN_SKELETON.md).

## Sources of truth

| Topic | Owner |
| --- | --- |
| Test architecture, gating policy, CI plan, results | [TEST_PLAN.md](TEST_PLAN.md) |
| Portable development setup | [LOCAL_DEVELOPMENT.md](LOCAL_DEVELOPMENT.md) |
| Release gates, pins, upgrade and rollback | [RELEASE.md](RELEASE.md) |
| Versioning policy, planned releases, branch flow | [VERSIONING.md](VERSIONING.md) |
| Completed work packages | [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) |
| Future work and priorities | [ROADMAP.md](ROADMAP.md), [archive](archive/) |
| Architecture decisions | [ADR index](adr/README.md) |
| Contributor and agent rules | [AGENTS.md](../AGENTS.md) |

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
or run `make parser-install`. From a source checkout, install the helper with
`npm ci --prefix runtime-helper` and then `make vendor-strudel`; helper and
`@strudel` versions are pinned in `runtime-helper/package-lock.json`, and local
ESM bundles with their licenses live under
`runtime-helper/public/vendor/@strudel/`.

`make install-dev-deps` installs only dev tooling with
`npm ci --ignore-scripts --omit=optional`. That command replaces
`runtime-helper/node_modules`, so it removes `playwright-core` and the optional
Strudel packages. Re-run `make install-runtime` after it before using the
hidden runtime.

`make types-check` uses `jsconfig.json` with strict `checkJs`. Its `paths`
mapping points bare `events` and `string_decoder` at their `@types/node`
declarations: a full `npm ci --prefix runtime-helper` installs browserify
shims for those Node built-ins, which would otherwise shadow the declarations
and produce errors inside `node_modules`. The mapping restores correct
resolution without disabling any check, so a full runtime install does not
break the deterministic gate.

All tracked `.md` files keep prose within 80 columns. `make md-width-check`
enforces this in `make check`, `make verify` and CI; run
`node scripts/md-width.mjs --fix` to reflow prose after editing. Markdown
tables,
fenced code blocks and single tokens that cannot fit (long links, inline code or
bare URLs) are exempt because wrapping them changes structure or meaning.
Headings are edited by hand rather than wrapped.

## Test layers and gating

Named layers are `all`, `unit`, `lsp`, `runtime`, `visual`, `picker`,
`observability`, `workspace`, `io`, `ux`, and `session`; the `integration` layer
is opt-in. `tests/run.sh` and `make test` are the authoritative test entry
points. Gating tests are deterministic and local: no real browser, visible
window, real LSP server, real Telescope, network access, or telemetry.
`make parser-install` is explicitly opt-in because it may download and build a
parser; it is never part of `check` or `verify`.

`STRDL_HELPER_TESTS` filters helper suites for direct
`node tests/helper/run.mjs` calls. `tests/run.sh` clears it on entry so a full
run cannot be narrowed by an ambient value; the `observability` and `io` layers
set it themselves.

## Opt-in interactive checks

`make wizard` opens a numbered picker for the opt-in interactive wizards —
`sidebar-manual`, `visual-matrix`, `scaffold-wizard`,
`source-highlight-wizard`, `mcp-manual`, `label-eval-manual`, the widget
parity walks, and the audio and external-I/O checks. `scripts/menu.mjs` owns
the catalog, and hidden Make aliases keep documented names such as
`make sidebar-manual` working. Both menus are operator checks owned by
[TEST_PLAN.md](TEST_PLAN.md) and their `docs/*_MANUAL.md` procedures; they
record human verdicts locally and never gate CI.

`make real-check` provides the same picker for the opt-in integration scripts
under `tests/integration/` (`STRDL_REAL_ENGINE`, `STRDL_REAL_LSP`,
`STRDL_REAL_TELESCOPE`, `STRDL_ABI_CHECK`), which never run in the required
gate. Set `CHECK=<id>` to launch one directly; existing target names such as
`make real-scaffold` remain as hidden aliases. `make real-scaffold` evaluates
the committed scaffold fixture in the hidden engine and checks that it
produces pattern events with no evaluation error. Pixel-level visual
correctness lives in these checks; the deterministic gate does not verify real
frames or terminal rendering.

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
