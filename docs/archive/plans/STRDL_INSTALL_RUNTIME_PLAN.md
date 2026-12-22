# Implementation plan — `:StrdlInstallRuntime`


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** this document owns the phased implementation of the in-editor
helper-dependency installer. Detailed requirements stay in
[ADR-0056](../../adr/0056-in-editor-runtime-dependency-install.md); open-work
priority and status stay in [ROADMAP.md](../../ROADMAP.md). Do not duplicate
them
here.

**Status:** Accepted by operator on 2026-12-17. Phase 0 is complete and Phase 1
is authorized. Target release: `v1.1.0` (minor, per ADR-0024).

## Sources and dependencies

| Topic | Owner |
| --- | --- |
| Decision and contract | [ADR-0056](../../adr/0056-in-editor-runtime-dependency-install.md) |
| Roadmap item R-107 | [ROADMAP.md](../../ROADMAP.md#r-107--strdlinstallruntime-command) |
| Release targets and semver | [VERSIONING.md](../../VERSIONING.md) |
| Doc-comment dialect | [DOCUMENTATION_STYLE.md](../../DOCUMENTATION_STYLE.md) |
| Test gating policy | [TEST_PLAN.md](../../TEST_PLAN.md) |
| Release gate and pins | [RELEASE.md](../../RELEASE.md) |
| Command/API surface | [PLUGIN_SKELETON.md](../../PLUGIN_SKELETON.md) §5 |

Phases are sequential: each depends on the exit criteria of the previous one.
An exit criterion is met only when its validation command and result are
recorded. Implementation alone is not completion.

## Phase 0 — Accept the decision

- **Depends on:** nothing.
- **Tasks:** operator accepts ADR-0056; R-107 is recorded as `Proposed` in the
  roadmap with links to the ADR and this plan; `VERSIONING.md` records R-107
  under `v1.1.0`.
- **Exit criteria:** ADR-0056 status is `Accepted` with a date; R-107 and the
  `v1.1.0` row exist; no code has been changed in this phase.
- **Recorded 2026-12-17:** ADR-0056 accepted; R-107 and the `v1.1.0` row are in
  place; no code changed. Phase 0 exit criteria met.

## Phase 1 — Installer module

- **Depends on:** Phase 0.
- **Tasks:** add `lua/strdl/runtime_deps.lua` with `plan()`, `summary()`, and
  `run(opts)`. Mirror `bootstrap.lua`: exact command
  `npm ci --prefix runtime-helper` in the plugin directory; prerequisite
  checks for `npm` and a writable plugin directory containing
  `runtime-helper/package.json`; `vim.ui.select` confirmation with
  `assume_yes`; `vim.system` runner with npm audit, fund, and update notices
  disabled; injected `runner`, `verify`, `select`, and `plugin_root`; explicit
  result with `ok`, `installed`, `message`, and `error`. Verify
  `node_modules/playwright-core/package.json` after a successful run and
  report it ready without running npm when already installed.
- **Documentation:** module-level LDoc block and a block above every named
  function, including private helpers, in the same change
  ([DOCUMENTATION_STYLE.md](../../DOCUMENTATION_STYLE.md)).
- **Exit criteria:** failures-first specs in a new
  `tests/unit/runtime_deps_spec.lua` cover plan construction, confirmation
  accept/cancel, missing `npm`, missing
  manifest, read-only directory, non-zero exit with stderr, missing
  `playwright-core` manifest after success, idempotent already-installed path,
  and `assume_yes`. Every npm call is an injected fake; no real npm, network,
  or filesystem install enters `make check`, `make verify`, or CI.
  `NO_COLOR=1 make verify` and `git diff --check` are green.
- **Recorded 2026-12-17:** focused spec 12/12; `NO_COLOR=1 make verify` green
  at 858/858 checks across 59 specs, with syntax, docs, types, width,
  whitespace and health clean. The full gate was unblocked by mapping bare
  `events` / `string_decoder` to their `@types/node` declarations in
  `jsconfig.json` (documented in `DEVELOPMENT.md`). Phase 1 exit criteria met.

## Phase 2 — Public API, command, and user docs

- **Depends on:** Phase 1.
- **Tasks:** add `strdl.install_runtime(opts)` to `lua/strdl/api.lua` delegating
  to `runtime_deps.run`, add the name to the delegation list in
  `lua/strdl/init.lua`, and add a thin `:StrdlInstallRuntime` wrapper with
  `nargs = 0` in `lua/strdl/commands.lua`. No logic in the command. No new
  keymapping, config key, or protocol field.
- **Docs in the same change:** command line and API entry in
  `PLUGIN_SKELETON.md` §5; `COMMANDS.md` provisioning section;
  `USER_MANUAL.md`; `doc/strdl.txt`; `README.md` installation section. Update
  command-enumeration and cheatsheet specs, including
  `tests/ux/onboarding_spec.lua`, so the new command is covered rather than
  silently excluded.
- **Exit criteria:** headless enumeration shows the new command and API;
  docs agree on name, scope, and opt-in nature; `NO_COLOR=1 make verify`,
  `make docs-check`, and `git diff --check` are green.
- **Recorded 2026-12-17:** `strdl.install_runtime` re-exported and delegated;
  `:StrdlInstallRuntime` registered and covered by the cheatsheet and command
  enumeration specs; command-surface docs updated. `NO_COLOR=1 make verify`
  green at 859/859 checks across 59 specs; `git diff --check` clean.
  Phase 2 exit criteria met.

## Phase 3 — Health discoverability

- **Depends on:** Phase 2.
- **Tasks:** change the `checkhealth` WARN in `lua/strdl/health.lua` to name
  `:StrdlInstallRuntime` as the next action while keeping the exact
  `npm ci --prefix runtime-helper` fallback for non-Neovim contexts. Keep the
  `helper_deps_missing` / `helper_deps_ready` report fields stable.
- **Exit criteria:** `tests/unit/health_spec.lua` asserts the command name and
  the unchanged no-warn path when `runtime.enable = false`; no new health
  field is added; `NO_COLOR=1 make verify` is green.
- **Recorded 2026-12-17:** the WARN names `:StrdlInstallRuntime` and keeps the
  shell fallback; `helper_deps_missing` / `helper_deps_ready` are unchanged and
  the disabled-runtime no-warn spec still passes. `NO_COLOR=1 make verify`
  green at 859/859 checks across 59 specs. Phase 3 exit criteria met.

## Phase 4 — Verification and release

- **Depends on:** Phase 3.
- **Tasks:** run the full local gate and required CI at the candidate commit;
  add a `v1.1.0` section to `CHANGELOG.md` with the new command and the
  ADR-0056 link; update `RELEASE.md` compatibility/status and the `v1.1.0`
  row in `VERSIONING.md`; mark R-107 `Done` with recorded evidence and move
  its full record to the current dated roadmap archive.
- **Exit criteria:** `NO_COLOR=1 make verify` green; required Linux/macOS
  Neovim 0.11/stable Node 24 matrix green at the release commit; no opt-in
  command in the required gate; release artifacts complete before any tag,
  merge, push, or GitHub release is requested. All Git-mutating operations
  need explicit per-command operator approval.
- **Recorded 2026-12-17:** R-103 and the R-102 reconciliation slipped to
  `v1.2.0` with the rationale in `VERSIONING.md`. The final candidate was
  `a9dc84d` after the macOS runner experiment was reverted; local gate green at
  859/859 checks and required CI green in run `50118389859`. The annotated
  `v1.1.0` tag and GitHub release were published after the gate, and R-107 was
  marked Done and moved to the dated roadmap archive. Phase 4 exit criteria
  met.

## Out of scope

- Auto-install on first start, evaluation, `setup()`, or `VimLeavePre`.
- Extending `:StrdlBootstrap` to install helper dependencies.
- New config keys, `config_version` bump, protocol version, or mapping.
- Downloading a browser, vendoring `node_modules`, or changing the
  plugin-manager `build` / `run` hooks added in `v1.0.1`.
- Changing the TypeScript/JSDoc check behavior for installed `node_modules`;
  that separate gate issue is tracked in `RELEASE.md` and is not gated on
  this work.
