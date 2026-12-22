# ADR-0050: Use LuaLS CLI for type checking, keep formatter and linter out

- **Status:** Accepted (2026-12-16) — advisory job only; required gate unchanged
- **Date:** 2026-12-16
- **Relates to:** [ADR-0023](0023-opt-in-tooling-bootstrap.md) (opt-in tooling),
  [ADR-0026](0026-privacy-and-security-boundaries.md) (no telemetry),
  [`LUA_TYPED_ANNOTATIONS_PLAN.md`](../archive/plans/LUA_TYPED_ANNOTATIONS_PLAN.md),
  [`DOCUMENTATION_STYLE.md`](../DOCUMENTATION_STYLE.md)

## Context

Every non-vendored Lua file now carries LuaLS-compatible `---@param`,
`---@return`, `---@field`, `---@module` and `---@private` annotations, and
`make docs-check` enforces tag form, parameter names, return tags, type tokens
and module paths with a zero-dependency Node script. `.luarc.json` gives
contributors editor diagnostics with `workspace.library` pointing at
`${env:VIMRUNTIME}`; it is not installed or invoked by the required gate.

The project's engineering rules now prefer typed code and ask that the
project's type checker be run during verification and kept in the build/CI gate
where one exists, with strict configuration and no blanket ignores. The
homegrown checker verifies annotation *agreement* but does not perform LuaLS
type inference, so a stronger checker is worth evaluating. Adding a dependency
still requires explicit operator approval.

### Evidence gathered (2026-12-16)

| Tool | Version / source | Licence | CI fit |
| --- | --- | --- | --- |
| Lua language server | latest stable `3.19.4`, published 2026-12-13 (GitHub releases API); Linux x64 asset sha256 `a43117ea088ff99c5b312e57c2d491d5fe4d31c9014550778d95aee1e356a558` | MIT (`LICENSE`, Copyright 2018 最萌小汐) | `--check <workspace> --checklevel=Warning` opens all workspace files, honours `.luarc.json`, writes `check.json` under `logpath` (default `./log`) and exits |
| StyLua | upstream repository | MPL-2.0 (`LICENSE.md`) | Formatter; would reformat 154 Lua files |
| Selene | upstream documentation and package metadata | MPL-2.0 | Linter; needs a custom Neovim standard library and would duplicate checker diagnostics |
| Luacheck | upstream repository | MIT (`LICENSE`, Copyright 2014–2018 Peter Melnichenko) | Linter; needs a Lua interpreter and custom `vim.*` globals in CI |

LuaLS `--check` and `--checklevel` are documented in the official Getting
Started and Diagnosis Report wiki pages. The annotation syntax in use is the
official `---@...` form; `@note` and `@throws` are documentation-only tags that
LuaLS ignores by design. Before this measurement `command -v
lua-language-server` was empty; the operator approved provisioning the pinned
tool solely for measurement.

## Decision (proposed, approval-gated)

- Evaluate LuaLS CLI `3.19.4` first as an **opt-in, `continue-on-error` CI job**
  driven by `workflow_dispatch advisory=true`. Pin the exact release and verify
  the downloaded asset against the sha256 above.
- Set the step's `VIMRUNTIME` from
  `nvim --headless -c 'echo $VIMRUNTIME' -c 'qa!'`
  before running `--check`, because `${env:VIMRUNTIME}` in `.luarc.json` is not
  populated by the setup action. Keep `Lua.telemetry.enable = false`.
- Add a Warning-level advisory job only after the vocabulary cleanup and triage
  recorded below. An Error-level job would pass with zero findings and would be
  a weak check.
- Do not add LuaLS to `make check`, `make verify` or the required CI matrix
  until its diagnostic count is measured, triaged, and the operator explicitly
  approves gating. Treat genuine findings as defects to fix, never as reasons
  to weaken or silence checks.
- Do not adopt StyLua or Selene for v1.0.0: both are MPL-2.0, and the formatter
  would churn 154 files near the tag. Luacheck is MIT but would add a Lua
  runtime dependency and overlap the existing checker; defer it too.
- Do not generate HTML API docs with LDoc; `doc/strdl.txt` remains the
  user-facing reference, and LDoc would need proof that it parses the union and
  generic type forms already in use.

## Rationale

LuaLS is the only candidate whose annotation dialect the project already uses,
so no second documentation language is introduced. Its MIT licence and
sha256-pinned release assets fit the provenance rules, and its headless
`--check` mode can consume the same `.luarc.json` contributors use. An advisory
job measures the real diagnostic count before any gate change, which avoids
destabilising the release with an unmeasured tool. The MPL tools impose
file-level obligations disproportionate to their value here, and formatting or
lint churn near the tag adds review cost without changing behavior.

## Measurement (2026-12-16)

The pinned Linux x64 asset was downloaded to `/tmp/opencode/luals` and verified
against the sha256 in the evidence table; `lua-language-server --version`
printed `3.19.4`. Both runs used
`VIMRUNTIME=/usr/share/nvim/runtime` and `NO_COLOR=1` with the repository's
`.luarc.json`.

| Command | Result |
| --- | --- |
| `lua-language-server --check . --checklevel=Error --logpath=/tmp/opencode/luals/log-error` | `Diagnosis completed, no problems found`; exit `0`. |
| `lua-language-server --check . --checklevel=Warning --logpath=/tmp/opencode/luals/log` | `Found 1818 problems in 95 files`; exit `1`. |
| Same command after defining aliases and migrating callbacks (`log3`) | `Found 1106 problems in 82 files`; exit `1`. |
| Same command after adding `@class` declarations and fixing `@field` order (`log5`) | `Found 1043 problems in 78 files`; exit `1`. |

The Warning-level output is dominated by categories that are artifacts of the
annotation vocabulary, not by proven code defects:

- `undefined-doc-name` for `bufnr`, `client`, `callback` and `window` — these
  are
  checker vocabulary tokens with no `---@alias` or `---@class` definition, so
  LuaLS cannot resolve them.
- `param-type-mismatch` and `redundant-parameter` — `function` is inferred as a
  zero-argument function, so callbacks annotated as `function` or `callback`
  appear to be called with too many arguments.
- `duplicate-set-field` — intentional monkey patches such as replacing
  `vim.api.nvim_ui_send` are reported as duplicate fields.
- `need-check-nil` — potentially real defects, but mixed into the above noise
  and not yet triaged individually.

The vocabulary cleanup added `types/strdl.lua` with `---@alias` definitions for
`bufnr`, `window`, `client` and `callback`, loaded through `workspace.library`,
and migrated 179 annotation type tokens from bare `function` to `callback`.
A second pass added 11 `---@class` declarations and corrected 21 type-first
`@field` tags. The Warning count fell from 1818 to 1106 and then to 1043, in
78 files; the dominant `param-type-mismatch` category largely disappeared.

The remaining baseline was triaged, not suppressed:

- `duplicate-set-field` (511) and most `need-check-nil` (293) come from test
  doubles in `tests/unit/sidebar_spec.lua` (424 and 132 respectively). Those
  tests replace module fields deliberately and assert `~= nil` before calls;
  LuaLS cannot narrow that pattern. No diagnostic was disabled.
- Only 15 unique `need-check-nil` findings are in production code; samples in
  `eval.lua`, `runtime/headless.lua` and `editor/providers.lua` are guarded by
  explicit nil checks that LuaLS does not narrow, so no defect was claimed.
- `doc-field-no-class` was eliminated (46 → 0) and `undefined-doc-name` fell
  from 43 to 23 by adding `---@class` declarations and correcting `@field`
  order. `deprecated` (53), `missing-return-value` (44) and `undefined-field`
  (35) remain advisory and are not suppressed.

CLI summary counts are authoritative; per-category counts come from the
captured output.

## Advisory job (added 2026-12-16)

The `advisory-types` job is in `.github/workflows/test.yml`, gated by
`workflow_dispatch advisory=true` with `continue-on-error: true` on
`ubuntu-latest`. It:

1. Check out the repository and install stable Neovim with
   `rhysd/action-setup-vim`.
2. Download `lua-language-server-3.19.4-linux-x64.tar.gz` to `$RUNNER_TEMP`,
   verify the sha256 in the evidence table, and extract it there.
3. Export `VIMRUNTIME` from
   `nvim --headless -c 'echo $VIMRUNTIME' -c 'qa!'`, then run
   `lua-language-server --check . --checklevel=Warning --logpath=$RUNNER_TEMP/luals/log`.
4. Print the diagnosis summary as informational output and leave the required
   matrix untouched.

The operator approved the job after triage. Its baseline is 1043 problems in
78 files; later dispatches should be compared against that baseline rather
than expected to be clean. The job has not been dispatched in CI here, so its
CI run is not yet verified.

## Consequences

- Editor annotations become machine-readable for both documentation and LuaLS;
  no source dialect change is needed.
- The required gate is unchanged. Any later gating decision needs a new
  approval and a recorded diagnostic triage.
- Provisioning the advisory job introduces a CI download verified against the
  pinned sha256. No telemetry is sent.
- The annotation checker and its failures-first suite remain the deterministic
  gate of record even if LuaLS is later adopted.

## Alternatives considered

- **Add LuaLS to the required gate now:** rejected because the 1043-finding
  baseline is dominated by test-double and inference artifacts; an untriaged
  gate risks false positives and rushed suppressions, which the engineering
  rules prohibit.
- **MPL formatter/linter now:** rejected on licence and churn grounds; revisit
  only with explicit approval and a separate ADR.
- **Standalone Lua interpreter in CI:** rejected because the tested runtime is
  the Lua embedded in Neovim; a separate interpreter tests a different target.
- **Teal / Luau:** rejected because they require a source rewrite or a runtime
  other than Neovim's plain Lua.

## Open items

- **Done:** aliases for `bufnr`, `client`, `callback` and `window` live in
  `types/strdl.lua` and load through `.luarc.json`; callback annotations use
  the `callback` alias; `@field` tags have `---@class` declarations. The
  Warning count dropped from 1818 to 1043 in 78 files.
- **Done:** the `advisory-types` job is in CI with the pinned sha256; ADR status
  is Accepted for the advisory-only decision.
- Dispatch the advisory job once with `advisory=true` and record its CI run and
  1043-finding baseline in `docs/TEST_PLAN.md`; that run is not yet verified
  here.
- Continue triaging `need-check-nil` and `undefined-field` findings as possible
  real defects; fix defects with regression tests rather than suppressing
  checks. Any required-gate decision needs a new approval and ADR amendment.
