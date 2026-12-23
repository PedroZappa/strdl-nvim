# ADR-0023: Opt-in tooling bootstrap instead of bundled or automatic installs

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0006](0006-optional-node-helper.md),
  [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0022](0022-upgrade-package-pins.md)

## Context

Users want one plugin to configure everything Strudel-related, including the
Tree-sitter parser and the language server. Today the plugin configures
filetype, queries, the LSP client, the hidden runtime, commands, and health, but
leaves dependency provisioning to the user: npm for the server and an opt-in
parser build. Three ways to close that gap were considered:

- bundle compiled artifacts in the repository;
- install automatically whenever `setup()` runs;
- provide an explicit, confirmed bootstrap action.

Bundling would put platform-specific `.so` files, a Node build, and upstream
licenses into a Lua plugin repository, with ABI mismatch and Windows/macOS
matrix problems. Automatic installation would create network and compiler side
effects during ordinary Neovim startup, break offline/deterministic behavior,
and widen the supply-chain surface without a consent boundary.

## Decision

- Add `strdl.bootstrap(opts)` and `:StrdlBootstrap`. By default they show a
  confirmation prompt containing the exact commands and target paths. Only an
  explicit invocation, or `{ assume_yes = true }`, proceeds.
- Install `strudel-lsp-server@<pinned>` into a user-owned prefix at
  `stdpath('data')/strdl/npm` with `npm install --prefix`, never with `sudo` and
  never into the global npm prefix. The plugin does not mutate `PATH`.
- Build the pinned parser with the existing `ts.install()` path (npm pack +
  `tree-sitter build`, ABI 15 guard, version marker).
- **Amendment (2026-12-23, ADR-0056 reconciliation):** the same confirmation
  also installs optional hidden-runtime helper dependencies (`npm ci --prefix
  runtime-helper`, verified via `playwright-core@1.65.1`) when the plugin
  directory is writable. Missing or unwritable plugin-directory prerequisites
  are skipped with a clear warning rather than failing LSP/parser provisioning;
  `strdl.install_runtime()` / `:StrdlInstallRuntime` remain available as a
  helper-only subset. One `:StrdlBootstrap` therefore covers a fresh setup.
- Resolve a bootstrapped server automatically: when `lsp.cmd` is the default
  bare command and the pinned binary exists under the data prefix, the LSP
  client and health report use that absolute path. No new config key or
  persistent config file is introduced.
- Check prerequisites first; report missing ones distinctly. npm auditing and
  the update notifier are disabled for the install command. The plugin emits no
  telemetry; npm still contacts the registry.
- Expose `make bootstrap` as a non-gated wrapper. Neither `check`, `verify`, nor
  CI invokes it. Tests inject fake runners, parser installers, and verification
  callbacks, so the deterministic gate never downloads or builds anything.

## Consequences

- A fresh machine can be set up with one explicit command, and later Neovim
  sessions find the installed server without user config changes.
- Dependencies remain outside the repository; no grammar, parser, or server
  code is vendored. License obligations stay with the published packages.
- Data-directory state is machine-local. Reinstalling Neovim data or changing
  pins requires another bootstrap; health reports the actual resolved command
  and versions.
- Supply-chain trust is explicit: exact version pins come from `config.lua`,
  but transitive npm resolution is handled by npm, not by a vendored lockfile.
- The deterministic suite is unaffected by machine state: specs stub
  `lsp_bin()` and inject all side effects.

## Alternatives considered

- **Vendor the compiled parser and server:** rejected for platform/ABI,
  repository size, and licensing reasons.
- **Auto-install in `setup()` :** rejected because hidden network/compiler work
  contradicts the local, auditable, no-telemetry design.
- **Global `npm install -g` :** rejected because it mutates a shared environment
  and may require elevated permissions; the user chose a user data prefix.
- **Documentation-only guidance:** rejected as insufficient convenience now
  that an explicit, testable bootstrap path is possible.
