# Release notes and checklist — `strdl.nvim`

**Status:** v0.1.0 release candidate prepared, not tagged. The deterministic
local gate and required CI are green on the first-release code line; the
v0.1.0 preparation commit must pass its own required run before tagging, and
publication remains a separate explicit decision.

## Compatibility pins

| Item | Pin |
| --- | --- |
| Neovim | Neovim 0.11+; `vim.ui.img` backend requires 0.13+ |
| Tree-sitter | ABI 15 |
| Parser | `tree-sitter-strudel@2.0.2`, language `strudel`, scope `source.strdl` |
| LSP server | `strudel-lsp-server@1.0.0` over stdio |
| Node | Node 24 required in CI; Node 26 opt-in |
| npm | `>=11 <12` for the published LSP server |
| Root config | `config_version = 1` |
| Helper envelope | `strdl/1` |
| Helper package | `strdl-runtime-helper` 0.1.0 (see `runtime-helper/package.json`) |
| Helper browser dependency | `playwright-core >=1.50.0 <2` (optional) |
| Helper Strudel packages | `@strudel/web@1.3.0`, `@strudel/repl@1.3.0`, `@strudel/draw@1.2.6` (exact optional dependencies) |
| Platforms | Linux and macOS required; Windows later/best-effort |

The helper lockfile and local Strudel ESM assets are present in the repository.
Exact `@strudel` versions come from `runtime-helper/package-lock.json` and the
vendored `package.json` files; each vendored package includes its AGPL license
file. Chromium remains a locally discovered executable and is reported by the
handshake, so no machine-specific version is fabricated as a release pin.

## Release notes summary

This first release provides editing and runtime integration for Strudel:
filetype and Tree-sitter support for `.strudel`/`.strdl`; published-v1 stdio LSP
support with conservative, capability-gated UX; an optional hidden/headless Node
and Chromium runtime with explicit per-session audio consent; deterministic
visual frame and native pattern-event pipelines; whole-buffer-default
evaluation with bounded history and non-modal feedback; and an optional
Telescope snippets picker with an action-identical fallback.

No telemetry is emitted. Composition text, frames, logs, and metrics stay
local. Performance numbers are advisory and are never sent anywhere.

## Required local checks

Run from the repository root:

```sh
NO_COLOR=1 make verify
make docs-tags && make clean
for script in tests/run.sh tests/integration/*.sh; do sh -n "$script"; done
git diff --check
```

`NO_COLOR=1 make verify` runs Lua syntax parsing, all deterministic Lua and
Node helper specs, and the structured health report. It never starts a real
browser, real server, real Telescope, network operation, or parser install.

Named deterministic layers are available through `make test-layer LAYER=<name>`
for `all`, `unit`, `lsp`, `runtime`, `visual`, `picker`, `observability`, and
`workspace`. Future layers (`io`, `ux`, `session`) report `SKIP` until their
work packages land. The `integration` layer is opt-in only.

## Required CI

The workflow in `.github/workflows/test.yml` defines required jobs on Linux and
macOS with Neovim 0.11 and current stable, using Node 24. Nightly Neovim and
Node 26 are advisory/opt-in. Windows, real Chromium, real Telescope, real LSP,
real image protocols, network access, and telemetry are excluded.

CI must be run and green on the release commit before tagging. The local
checks above do not substitute for a workflow run. Required run 46315070324
passed all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs at candidate
commit `670e07a`, and run 46315665788 passed the same matrix at code commit
`1c44c25`; advisory jobs were skipped. These runs complete WP7, but the
v0.1.0 preparation commit still needs its own green run before tagging. No
tag or publication has been performed.

## Opt-in checks

These are local, explicit, and never part of the required gate:

```sh
STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh
STRDL_REAL_ENGINE=1 node tests/integration/real_engine_perf.mjs
STRDL_REAL_ENGINE=1 node tests/integration/real_engine_controls.mjs
STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh
STRDL_REAL_TELESCOPE=1 sh tests/integration/real_telescope.sh
STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh
```

Each script prints `SKIP` unless its opt-in variable is set and required local
prerequisites are present. No script installs software or contacts a network
service.

## Release blockers

- Required CI passed on candidate commit `670e07a` in run 46315070324 and on
  code commit `1c44c25` in run 46315665788 for Linux and macOS with Neovim
  0.11 and current stable and Node 24. The v0.1.0 preparation commit must also
  have a green required run before any tag is created.
- Real hidden-Chromium startup, draw-canvas PNG capture, no-autostart evaluation,
  stop cancellation, and the panic control sequence are verified locally with
  bundled local Strudel assets; Hydra capture remains gated for WP9.
- The real published LSP smoke passed locally against the pinned
  `strudel-lsp-server@1.0.0`, including client attach, exact settings keys, and a
  `textDocument/documentSymbol` response. Real Telescope registration and action
  verification passed locally.
- The pinned parser is installed locally and active Tree-sitter highlighting was
  confirmed with `:checkhealth strdl` and `STRDL_ABI_CHECK=1`.
- `runtime-helper/package-lock.json`, vendored `package.json` files, and
  `LICENSE` files exist and provide the exact `@strudel` pins and provenance.
- AGPL-3.0 compatibility for bundled helper packages was verified from npm
  metadata and the installed package metadata/licenses; see
  [ADR-0020](adr/0020-local-strudel-assets.md).

## Known limitations

- Real audio playback and Hydra capture still require a local Chromium and the
  optional runtime; the opt-in smoke verified startup, connect, no-audio evaluate,
  draw-canvas PNG capture, stop cancellation, panic controls, and quit, but not
  audio or Hydra capture. The real control check verifies client-visible
  suppression; an already-started `page.evaluate` cannot be aborted, and Lua
  panic barrier ordering remains covered by deterministic fakes.
- Real Hydra capture remains gated on licensing/version approval (WP9). WP10's
  deterministic project config, snippet trust/recents/favorites, and local
  sample browsing are implemented and locally verified; opt-in real Telescope
  and real LSP checks were not re-run for that increment. Exports, OSC/WebMIDI,
  onboarding, and multi-session remain follow-on work (WP11–WP13).
- WP8 metrics are advisory; `make perf-advisory` records local synthetic
  median/p95 timing and frame-throughput fps, while `make real-engine-perf` and
  `make real-engine-controls` verified real hidden-engine frame bursts, heavier
  no-autostart evaluation, stop cancellation, panic controls, and bounded helper
  counters. All results are in `docs/TEST_PLAN.md`; no timing budget gates CI.
- `strudel-lsp-server@1.1.0` is published and passed the same opt-in smoke as an
  advisory compatibility check; the locked `1.0.0` pin is unchanged and post-v1
  capabilities are not consumed.
- WP5 is DONE; `:StrdlTutorial` and bare `:Strdl` remain local stubs until their
  full onboarding UX lands in WP12. `:StrdlPerf` reports the implemented WP8
  counters.
