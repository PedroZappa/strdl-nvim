# AGENTS.md — `strdl.nvim`

## 0. Scope and precedence

These rules supplement the user's global operating principles. Global safety,
privacy, and permission boundaries win over anything here. An explicit user
instruction in the current conversation wins over both.

Keep detailed requirements in the dedicated documents below. This file defines
how agents work in this repository; it is not a second specification.

## 1. Project purpose

Build and maintain `strdl.nvim`, a Neovim plugin for
[Strudel](https://codeberg.org/uzu/strudel)
live coding. The plugin is an **editor integration and runtime client**, not a
language server. It provides:

- filetype and Tree-sitter editing support for `.strudel` / `.strdl`;
- a client for the published `strudel-lsp-server@1.8.0`;
- a hidden/headless Node + Chromium runtime with no visible browser window;
- image-only inline `@strudel/draw` visuals through `vim.ui.img`;
- explicit, local, auditable workflows with no telemetry.

Design for Neovim 0.11+ and the latest stable Strudel release while keeping
future Strudel compatibility in mind.

## 2. Sources of truth

| Document | Ownership |
| --- | --- |
| `SPEC.md` | Product and technical specification; locked decisions |
| `docs/IMPLEMENTATION_PLAN.md` | Completed work packages, status, dependencies, exit criteria |
| `docs/ROADMAP.md` | Future improvements, deferred items, priorities, production-readiness backlog |
| `docs/VERSIONING.md` | Semver policy, planned release grouping, `dev` / `main` branch flow |
| `docs/TEST_PLAN.md` | Test architecture, gating policy, CI plan |
| `docs/PLUGIN_SKELETON.md` | Canonical config schema, API/command surface, protocol and visual/session contracts |
| `doc/strdl.txt` | User-facing Vim help and command/API reference |
| `docs/DOCUMENTATION_STYLE.md` | In-code doc-comment dialect, tags and coverage rules |
| `docs/adr/` | Accepted architectural decisions |
| `docs/RELEASE.md` | Current release status, compatibility matrix, pins, upgrade/rollback |
| `docs/USER_MANUAL.md` | Guided user workflow, detailed behavior and troubleshooting |
| `docs/COMMANDS.md` | Compact command index (derived reference) |
| `docs/DEVELOPMENT.md` | Contributor workflow summary; links to test, setup, and release owners |
| `docs/LOCAL_DEVELOPMENT.md` | Portable source-checkout setup and dev sessions |
| `scripts/menu.mjs` | Frozen catalogs of opt-in wizards and real checks |
| `README.md` | Installation and quick start |
| `tests/run.sh` | Authoritative test entry point |
| `Makefile` | Developer workflow wrappers |
| `runtime-helper/package-lock.json` | Exact helper dependency pins |

This is the **single** source-of-truth table; other docs link here rather than
defining competing ownership tables. Update the relevant document whenever
implementation changes its area. Do not duplicate substantial detail across
documents; link to the owner instead. If documents conflict, identify the
inconsistency and resolve it explicitly rather than silently choosing a
convenient interpretation.

### Before you commit

- Keep the deterministic gate green: `NO_COLOR=1 make verify` (Lua syntax,
  `tests/run.sh`, typed in-code doc coverage, strict JS types, 80-column
  Markdown width, whitespace, structured health). Named opt-in checks live in
  `scripts/menu.mjs` and never gate CI.
- Document every new non-vendored `.lua`, `.js` or `.mjs` file and named
  function with typed `---` / JSDoc blocks per `docs/DOCUMENTATION_STYLE.md`.
- Follow per-command Git approval in §9 and the `dev` → `main` release flow in
  `docs/VERSIONING.md`; never push or tag without explicit approval.

Always distinguish **planned** behavior from **implemented** behavior. Do not
mark a work package complete until its exit criteria are verified.

## 3. Core technical constraints

### Neovim and Lua

- Target Neovim 0.11+ and use built-in `vim.lsp`; `nvim-lspconfig` is not
  mandatory.
- Follow the standard plugin layout: `plugin/`, `ftdetect/`, `ftplugin/`,
  `lua/strdl/`, `queries/strudel/`, `doc/`.
- Keep bootstrap files thin. Public API lives in `lua/strdl/init.lua`; user
  commands should be thin wrappers around Lua API functions, never duplicate
  logic.
- Prefer explicit buffer numbers; there is no hidden synced buffer.
- Do not mutate buffer contents for editing setup, filetype detection, folds,
  or highlighting.
- Use `snake_case` for locals and functions, `UPPER_SNAKE_CASE` for constants,
  and `M` for module tables. Avoid new globals except deliberate plugin load
  guards such as `vim.g.loaded_strdl`.

### LSP client

- Consume `strudel-lsp-server@1.8.0` over stdio through built-in `vim.lsp`.
- Forward only `strudelLsp.diagnostics.enabled`,
  `strudelLsp.diagnostics.severity`, and `strudelLsp.inlayHints.enabled`.
- Do not depend on post-v1 server additions such as pull diagnostics or
  semantic-token delta negotiation.
- Gate mappings through `client:supports_method()` and avoid overriding
  Neovim defaults. Use `grr`, never bare `gr`, for references.
- Editor-specific examples and clients stay separate from the server contract.

### Tree-sitter

- Use ABI 15 with parser pin `tree-sitter-strudel@2.2.1`, language `strudel`,
  and scope `source.strdl`.
- Ship only the official `highlights.scm` and `locals.scm` under
  `queries/strudel/`. Do not invent upstream query files.
- Do not copy the grammar, generated parser, or bindings into this repository.
- Detect existing parsers automatically. Building the pinned parser is opt-in
  through `parser.auto_install = true` or `require('strdl.ts').install()`.
- Fail loudly on ABI mismatch; do not silently fall back to an incompatible
  parser.
- Keep Tree-sitter syntax-only. Semantic behavior comes from the LSP.

### Runtime, consent, and protocol

- Runtime default is hidden/headless; no visible browser window is acceptable.
- `runtime.engine.autoplay_gesture` is `false` or `'prompt'` only. Audio starts
  require an explicit per-session grant via `:StrdlEnableAudio` /
  `strdl.grant_autoplay()`.
- Root config is `config_version = 1`; helper envelopes are
  `version = 'strdl/1'`.
- Reject unknown protocol versions rather than assuming compatibility; migrate
  older configs reload-safely with non-modal notices.
- Session states are `start`, `quit`, `connect`, and `disconnect`. `disconnect`
  detaches transport without killing the helper. `VimLeavePre` cleans up.
- Evaluation has no hidden synced buffer: pass an explicit `bufnr`. No-argument
  eval means whole `buffer`. Auto-eval is `refresh_only` by default and cannot
  start a set. In-flight policy is `latest`; history is bounded.
- Visuals are image-only: real `@strudel/draw` canvas PNG frames are placed
  inline under the evaluated code line by `vim.ui.img`. There is no text
  renderer, managed window, or layout; helper source names are internal
  transport details (ADR-0041, ADR-0044).
- Snippet pick actions never evaluate automatically.

### Platform and dependencies

- Linux and macOS are first-release targets; Windows is later/best-effort.
- Avoid new dependencies. Before proposing one, check necessity, maintenance,
  compatibility, security posture, and license.
- Tooling provisioning is opt-in: `:StrdlBootstrap` / `strdl.bootstrap()`
  installs
  the pinned LSP into the user data prefix and builds the pinned parser only
  after confirmation. Never install, download, or build from `setup()` or the
  required test gate; see ADR-0023.
- Ask for explicit approval before installing dependencies, software, or
  optional tooling.

## 4. Code quality

- Keep modules cohesive and responsibilities explicit.
- Prefer simple, readable implementations over premature abstraction.
- Handle errors explicitly; never silently swallow command, protocol, or parser
  failures.
- Keep comments concise and useful; do not restate obvious code.
- Preserve compatibility unless a change is required and authorized.
- Do not weaken validation, consent, sandboxing, or cleanup behavior to make a
  task easier.
- Do not suppress tests, linters, type-like checks, or known failures merely to
  make validation pass.

### 4.1 In-code documentation (mandatory)

- Every non-vendored `.lua`, `.js` and `.mjs` file must have a module-level doc
  block and a doc block immediately above every named function definition.
  Anonymous inline callbacks are exempt; named helpers are not.
- Use LDoc-style `---` blocks for Lua and JSDoc `/** ... */` blocks for
  JavaScript. Document the contract — parameters, returns, side effects and
  errors — not the implementation line by line.
- `docs/DOCUMENTATION_STYLE.md` is the source of truth for dialect, tags and
  examples. Follow it exactly.
- Add or update doc blocks **in the same change as the code**. An undocumented
  new function means the change is incomplete, even if tests pass.
- `make docs-check` is a required gate (part of `make check` / `make verify`).
  Never weaken or bypass it to land a change. Vendored code under
  `runtime-helper/node_modules/**` and `runtime-helper/public/vendor/**` is
  third-party and is never edited for documentation.

## 5. Testing and continuous validation

- `tests/run.sh` and `make test` are the authoritative current test entry point.
- Gating tests are deterministic and local: no real browser, visible window,
  real LSP server, real Telescope, network access, or telemetry.
- Every layer must have a helper-absent path; `runtime.enable = false` and
  `provider = 'noop'` are first-class modes.
- Use fakes that mirror only the contracts in `docs/PLUGIN_SKELETON.md`.
- Every bug fix must add or update a regression test that fails before the fix.
- Run focused checks after meaningful changes and broader checks before
  declaring work complete.
- Report exactly which commands were run and which were not. Never claim a
  test, build, or behavior passed unless it was actually executed.
- Record validation commands, results, and known limitations in the change
  description or relevant documentation.

## 6. Makefile workflow

- The `Makefile` is the canonical developer entry point. Keep `help` and
  `.PHONY` consistent with available targets.
- Makefile rules delegate to the real scripts and Neovim commands; they do not
  replace `tests/run.sh`, documentation, or configuration as sources of truth.
- Keep only targets that do real work. Do not add placeholders for future work.
- `make parser-install` is explicitly opt-in because it may download and build
  a parser. Never run it as part of `check`, `verify`, or `ci`.
- If a new workflow or tool is introduced, add a working target for it in the
  same change.

## 7. Roadmap and decisions

- `docs/IMPLEMENTATION_PLAN.md` is the completed work-package record. Future
  improvements are owned by `docs/ROADMAP.md`; do not add a backlog to the plan.
- Each roadmap item must state the problem, proposed outcome, dependencies, and
  exit criteria. Do not claim an item complete early.
- Record significant deviations in `docs/ROADMAP.md` or a new ADR.
- Do not reopen completed historical records without an explicit decision.
- For significant architectural decisions, explain the problem, list viable
  alternatives, give a recommendation and rationale, then stop and request
  approval when the decision materially affects architecture, compatibility,
  licensing, or project direction. Record accepted decisions in `docs/adr/`.

## 8. Licensing and provenance

- `LICENSE` contains the GNU Affero General Public License v3. Do not change,
  replace, or dual-license the project without explicit approval.
- Preserve copyright and attribution notices.
- Verify authoritative licenses before reusing external code, queries, assets,
  or dependencies. Resolve conflicting license metadata before adoption.
- Distinguish inspiration from actual code reuse; record significant reuse and
  evidence in `docs/adr/`.
- Do not vendor the Tree-sitter grammar or generated parser.

## 9. Agent safety and Git permissions

- Read-only Git inspection is unrestricted.
- Every Git command that modifies repository state requires explicit
  per-command approval, including `add`, `commit`, `push`, `stash`, `switch`,
  `restore`, `reset`, `rebase`, `merge`, `clean`, and config changes.
- Never commit unless explicitly requested. Never amend, rebase, reset,
  force-push, or otherwise rewrite history without explicit approval.
- There is **no** automatic post-commit push. Do not run `git push` unless the
  user explicitly asks for that command.
- Ask before using `sudo`, deleting files or directories, performing database
  migrations, executing untrusted scripts for the first time, or taking other
  destructive or difficult-to-reverse actions.
- Do not expose credentials, tokens, private data, or machine-specific secrets
  in output, logs, commits, or documentation.

## 10. Definition of done

A task is complete only when all applicable requirements are satisfied:

- behavior matches the authoritative documentation;
- changes are in scope and introduce no unnecessary complexity;
- relevant tests are added or updated;
- existing tests and integration boundaries are verified;
- applicable checks and benchmarks are run and outcomes reported honestly;
- documentation is updated where behavior, setup, or architecture changed;
- no known failures or material unresolved issues remain;
- remaining work and limitations are stated plainly.
