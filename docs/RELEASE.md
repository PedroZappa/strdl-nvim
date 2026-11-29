# Release notes and checklist — `strdl.nvim`

**Status:** first-release candidate, not tagged. The deterministic local gate is
in place, but the checks listed under **Release blockers** must be completed
before a release is published.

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
| Helper Strudel packages | `@strudel/web`, `@strudel/repl`, `@strudel/draw` `^1.3.0` (optional peers) |
| Platforms | Linux and macOS required; Windows later/best-effort |

The helper lockfile and bundled local Strudel assets are **not yet present** in
the repository. Do not invent exact `@strudel` or Chromium release numbers;
record them from `runtime-helper/package-lock.json` and the vendored asset
manifest before tagging a release.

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
for `all`, `unit`, `lsp`, `runtime`, `visual`, `picker`, and `observability`.
Future layers (`workspace`, `io`, `ux`, `session`) report `SKIP` until their
work packages land. The `integration` layer is opt-in only.

## Required CI

The workflow in `.github/workflows/test.yml` defines required jobs on Linux and
macOS with Neovim 0.11 and current stable, using Node 24. Nightly Neovim and
Node 26 are advisory/opt-in. Windows, real Chromium, real Telescope, real LSP,
real image protocols, network access, and telemetry are excluded.

CI must be run and green on the release commit before tagging. The local
checks above do not substitute for a workflow run.

## Opt-in checks

These are local, explicit, and never part of the required gate:

```sh
STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh
STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh
STRDL_REAL_TELESCOPE=1 sh tests/integration/real_telescope.sh
STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh
```

Each script prints `SKIP` unless its opt-in variable is set and required local
prerequisites are present. No script installs software or contacts a network
service.

## Release blockers

- Required CI must pass on the release commit for Linux and macOS, Neovim 0.11
  and current stable, with Node 24.
- Real hidden-Chromium startup and capture must be verified with bundled local
  Strudel assets; WP3 and WP4 stay PARTIAL until then.
- Real published LSP and real Telescope smoke checks are opt-in but should be
  recorded in the release notes before tagging.
- The pinned parser must be installed locally so active Tree-sitter highlighting
  can be confirmed with `:checkhealth strdl` and `STRDL_ABI_CHECK=1`.
- `runtime-helper/package-lock.json` and the vendored asset manifest must exist
  and provide the exact `@strudel` and Chromium pins recorded in this file.
- AGPL-3.0 compatibility for bundled helper packages must be verified before
  distribution.

## Known limitations

- Real audio playback, draw-canvas capture, and Hydra capture depend on optional
  local helper dependencies that are not installed or vendored by the gate.
- Full draw view selection, accessibility fallbacks, project-local config,
  snippet trust/recents, samples, exports, OSC/WebMIDI, onboarding, and
  multi-session are post-first-release work (WP9–WP13).
- WP8 metrics are advisory and measured only with local synthetic fixtures;
  real hidden-engine high-rate timing remains unverified. `:StrdlTutorial`
  and bare `:Strdl` remain local stubs until their full UX lands; `:StrdlPerf`
  reports the implemented WP8 counters.
