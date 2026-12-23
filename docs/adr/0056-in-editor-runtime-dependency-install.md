# ADR-0056: In-editor installation for hidden-runtime helper dependencies

- **Status:** Accepted (2026-12-17). Authorizes the implementation plan in
  [`STRDL_INSTALL_RUNTIME_PLAN.md`](../archive/plans/STRDL_INSTALL_RUNTIME_PLAN.md).
- **Date:** 2026-12-17
- **Relates to:** [ADR-0006](0006-optional-node-helper.md) (optional Node
  helper), [ADR-0023](0023-opt-in-tooling-bootstrap.md) (opt-in tooling),
  [ADR-0024](0024-v1-api-stability.md) (API stability tiers),
  [ADR-0026](0026-privacy-and-security-boundaries.md) (privacy boundary),
  [`VERSIONING.md`](../VERSIONING.md),
  [`STRDL_INSTALL_RUNTIME_PLAN.md`](../archive/plans/STRDL_INSTALL_RUNTIME_PLAN.md)

## Context

`v1.0.1` made a missing `playwright-core` actionable: the helper error names
the install command and `:checkhealth strdl` warns headless users before the
first set. New lazy.nvim and packer installs also get the install step through
the `build` / `run` hooks. Existing installs and source checkouts still need a
shell command — `:!npm ci --prefix runtime-helper` — which is a raw escape,
not part of the plugin's command surface.

ADR-0023 deliberately put LSP and parser provisioning behind an explicit,
confirmed `:StrdlBootstrap` and rejected automatic installs from `setup()`.
The same boundary should apply to helper dependencies. Adding a new `:Strdl*`
command changes the documented surface, so ADR-0024 classifies it as a stable
addition and therefore a minor release (target `v1.1.0`), not a patch.

The existing `strdl.bootstrap` module already establishes the pattern to
reuse: a `plan()` describing exact commands and paths, a `summary()` shown to
the user, `vim.ui.select` confirmation with `assume_yes` for scripts, a
`vim.system` runner with npm audit/funding/update notices disabled, injected
collaborators for deterministic tests, and no call from `setup()` or the test
gate (ADR-0023).

## Decision

- Add `strdl.install_runtime(opts)` and a thin `:StrdlInstallRuntime` command
  wrapper. Keep it as a helper-only subset for users with a global LSP or a
  manager `build` hook; it has a different target (`<plugin>/runtime-helper`)
  and scope than `:StrdlBootstrap`.
- **Amendment (2026-12-23):** `:StrdlBootstrap` now includes the helper
  dependency step under its single confirmation (skipping missing/unwritable
  plugin directories with a warning), so a fresh install needs only one
  in-editor command. `:StrdlInstallRuntime` keeps its standalone contract and
  remains non-destructive when helper deps are already satisfied.
- The operation installs only the helper's npm dependencies with
  `npm ci --prefix runtime-helper`, run in the plugin directory. It never
  downloads a browser, uses `sudo`, changes global npm, downloads the parser,
  or installs the LSP. `playwright-core` remains the only package checked for
  install success; it is already pinned by `runtime-helper/package-lock.json`.
- Before running anything, show a confirmation containing the exact command
  and target directory, that npm contacts the registry, and that the plugin
  emits no telemetry. Cancelling is a no-op. `assume_yes = true` skips the
  prompt for scripted use; an injected runner makes tests deterministic.
- Check prerequisites first: `npm` on `PATH` and a writable plugin directory
  containing `runtime-helper/package.json`. A read-only plugin store fails
  with an actionable message pointing to the `build` / `run` hook instead.
  On success verify `runtime-helper/node_modules/playwright-core/package.json`
  and emit a non-modal, one-line result; on failure report the exit code and
  stderr without swallowing them.
- The effective result is idempotent: when `playwright-core` is already
  present, report it ready without running npm again.
- Change the health WARN to name `:StrdlInstallRuntime`; keep the existing
  `helper_deps_missing` / `helper_deps_ready` report fields and the exactly
  three whitelisted `strudelLsp` settings keys unchanged. Add no config key,
  protocol version, or mapping.
- Do not add a new npm dependency for the installer itself, and do not call
  the installer from `setup()`, `VimLeavePre`, the runtime start path, the
  evaluation path, `make check`, `make verify`, or CI.

## Rationale

A confirmed in-editor command preserves the consent boundary of ADR-0023
while removing the shell round trip. Reusing the bootstrap shape keeps the
implementation small, testable, and visually consistent with the tooling users
already know. Keeping the installer separate from `:StrdlBootstrap` avoids
widening an accepted contract silently and avoids running `npm ci` — which
replaces `node_modules` — behind a command whose stated scope is the LSP and
parser in the user data prefix.

## Consequences

- One new stable command and one new canonical API function: the command
  tables in `PLUGIN_SKELETON.md`, `COMMANDS.md`, `USER_MANUAL.md`,
  `doc/strdl.txt`, and the onboarding cheatsheet must be updated in the same
  change; specs that enumerate registered commands must be updated too.
- ADR-0023's statement that bootstrap is "the sole installer" is amended by
  this decision: bootstrap remains the sole installer of LSP/parser, and the
  new module is the sole installer of helper npm dependencies.
- Users with a read-only plugin directory keep using the manager hook; the
  command reports that explicitly rather than attempting a doomed install.
- The deterministic gate stays local: every npm invocation is injected in
  tests, and no required check downloads or installs anything.
- Because this adds to the stable surface under ADR-0024, it is a minor
  release (`v1.1.0`) with a changelog note; no config migration is needed.

## Alternatives considered

- **Fold the install into `:StrdlBootstrap` :** originally rejected to preserve
  a narrow consent scope; **accepted by the 2026-12-23 amendment** above with an
  explicit amendment to ADR-0023, a single confirmation listing the exact
  `npm ci --ignore-scripts` command, and a non-fatal skip for unwritable plugin
  directories. `:StrdlInstallRuntime` remains available as a helper-only subset.
- **Auto-install on first `:StrdlStart` / evaluation:** rejected. It puts a
  registry call inside the live-coding path and weakens the explicit-consent
  boundary. It could only be offered as a default-off opt-in with its own ADR.
- **Shell-only instructions:** rejected as insufficient convenience; the
  whole point of this change is an in-editor workflow.
- **Vendor `node_modules` :** rejected for size, platform binaries, licensing,
  and supply-chain provenance; ADR-0023 already rejects bundling artifacts.
- **Rely only on plugin-manager `build` / `run` hooks:** kept as the primary
  path for new installs, but it does not help existing installs or source
  checkouts, so it is not a complete answer.
