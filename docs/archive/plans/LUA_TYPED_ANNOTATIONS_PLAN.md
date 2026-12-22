# Typed Lua annotations and CI Lua environment plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** proposed roadmap item R-98 (typed function annotations and explicit
Lua environment). This document owns the phases, dependencies and
exit criteria; `ROADMAP.md` owns priority and status. `DOCUMENTATION_STYLE.md`
remains the source of truth for the annotation dialect; this plan records the
decisions that change it.

**Status (2026-12-16): waves 1 and 2 implemented and gated; phase 3 proposed.**
The operator approved Level 1+2 tooling and a core-modules-first rollout. Phase
0 (dialect, `.luarc.json`, CI Lua version), Phase 1 (typed tag enforcement plus
failures-first fixtures), Phase 2 waves 1 and 2 (all non-vendored Lua files) and
the JSDoc `@param` name check are in the tree. Phase 3 is recorded in
[ADR-0050](../../adr/0050-typed-lua-tooling.md): LuaLS was provisioned for
measurement, the vocabulary was cleaned up, and an advisory-only
`advisory-types` CI job was added (Accepted for advisory use). No tool has
entered `make check`, `make verify` or the required matrix; gating still needs
explicit approval and a triaged baseline.

## Decisions taken

1. **Level 1+2:** require typed `@param` /`@return` tags on functions and
   enforce
   them with the existing zero-dependency `scripts/check-doc-comments.mjs`;
   add a `.luarc.json` so editors use the same annotations. No new CI tool.
2. **Core modules first:** annotate the public API and contract modules before
   the v1.0.0 tag; tests, harness and visualizer internals follow in a later
   wave.
3. Keep the required gate deterministic, local and dependency-free. No install,
   download, browser, server or network step is added to `make check`,
   `make verify` or CI.
4. Do not add a standalone Lua interpreter to CI. The faithful environment for
   a Neovim plugin is the Lua embedded in the supported Neovim versions.

## Verified starting point (2026-12-16)

- `node scripts/check-doc-comments.mjs` passes on 248 non-vendored `.lua`,
  `.js` and `.mjs` files.
- `make syntax` parses 154 Lua files through Neovim's own Lua runtime and
  passes.
- `NO_COLOR=1 make verify` and the required CI matrix are the gate of record;
  see `TEST_PLAN.md` and `RELEASE.md` for the recorded run IDs.
- CI pins Neovim `v0.11.0` and `stable` on Ubuntu/macOS and Node 24 via
  `rhysd/action-setup-vim` and `actions/setup-node`; nightly, Node 26 and
  Windows remain opt-in advisory jobs.
- Locally installed Neovim reports `LuaJIT 2.1.1795877850` and
  `VIMRUNTIME=/usr/share/nvim/runtime`. These are local observations, not
  release pins; CI records its own values in the "Show tool versions" step.
- `scripts/check-doc-comments.mjs` checks only *presence*: a module doc block
  near the top and a `---` block immediately above each named function. It does
  not parse tags, compare them with signatures, or validate type names.
- `docs/DOCUMENTATION_STYLE.md` is internally inconsistent: its tag table gives
  `@param {type} name Description`, while the worked example gives
  `@param opts table|nil ...`. LDoc and LuaLS expect different orders. The
  checker currently accepts both.

## Tooling evaluation

| Candidate | Decision | Reason |
| --- | --- | --- |
| Extend `check-doc-comments.mjs` with tag and signature checks | Adopt (Level 1) | Zero dependency; deterministic; fixes the real gap in the current gate. |
| `.luarc.json` with Neovim runtime as workspace library | Adopt (Level 2) | Editor-only; makes the existing annotations useful without an install step. |
| LuaLS CLI `--check` in CI | Defer, advisory, ADR required | New pinned tool; initial diagnostic count unknown; do not destabilise the tag. |
| Stylua | Defer, ADR required | New dependency and likely a one-time reformat of 154 files near the release. |
| Luacheck / Selene | Defer, advisory, ADR required | New dependency; `vim.*` and harness globals need a careful config; findings unmeasured. |
| LDoc HTML output | Defer | New Lua dependency; must first prove it parses the project's union/generic type forms; would duplicate `doc/strdl.txt`. |
| Teal / Luau | Reject | Requires a source rewrite or a different runtime; incompatible with shipping plain Lua to Neovim. |
| Standalone Lua in CI | Reject | Less representative than the Lua embedded in the tested Neovim versions. |

Any deferred tool that adds a dependency requires explicit operator approval and
an ADR covering necessity, licence, compatibility, security posture and
maintenance cost before it enters `make check`, `make verify` or CI.

## Annotation dialect

Settle on one LuaLS-compatible form so documentation and editor type checking
share a single source of truth:

```lua
--- Resolve the effective configuration from user and project sources.
--
-- Merges `project` into `opts`, validates the result and publishes notices.
-- @param opts table|nil Explicit setup() options; wins over `project`.
-- @param project table|nil Project-file config; migrated before merging.
-- @return boolean Whether validation succeeded.
-- @return table Config table on success, or a list of error strings.
-- @see config.defaults
function M.setup_sources(opts, project) ... end
```

Rules to add to `DOCUMENTATION_STYLE.md` in the same change:

- `---@param name type Description` (name first), matching LuaLS. Optional
  parameters keep the codebase's existing `type|nil` union form rather than
  introducing a second marker.
- `---@return type Description`, one per returned value, in order.
- `---@field name type Description` for documented table shapes; `---@class`
  only where a shape is reused.
- Type tokens come from the vocabulary below; unions use `|`, arrays use
  `type[]`, maps use `table<key,value>`.
- A function with parameters or a non-empty return must carry typed tags; a
  purely side-effecting function may omit `@return`.
- Anonymous inline callbacks stay exempt; named helpers are not.

### Type vocabulary

Start with the tokens already used in the codebase so no annotation introduces
a new spelling: `string`, `number`, `boolean`, `table`, `function`, `nil`,
`userdata`, `thread`, `any`, `string[]`, `table<string,any>`, `bufnr`, `client`,
`callback`, plus `|` unions such as `string|false`. Record each addition in
`DOCUMENTATION_STYLE.md`, not in the checker alone.

## Phase 0 — Dialect and environment lock (blocking)

- Resolve the `@param` order inconsistency in `DOCUMENTATION_STYLE.md` and state
  the single LuaLS-compatible form.
- Add `.luarc.json` with `workspace.library` pointing at the Neovim runtime
  discovered from `nvim --headless -c 'echo $VIMRUNTIME'`, plus the project
  root. Configure it for editor diagnostics only; CI does not install LuaLS.
- Add the embedded Lua version to the "Show tool versions" step in
  `.github/workflows/test.yml` using `jit.version` / `_VERSION`.
- Record the environment in `TEST_PLAN.md` (toolchain table) and `RELEASE.md`
  (compatibility pins): Neovim 0.11/stable, Node 24, embedded Lua as reported
  by CI, no standalone Lua toolchain.

**Exit:** `NO_COLOR=1 make verify` green; `git diff --check` clean; CI log shows
Neovim and Lua versions; no new dependency added.

## Phase 1 — Enforce typed annotations (blocking for v1.0.0)

- Extend `scripts/check-doc-comments.mjs` to:
  - parse the parameter and return tags of each function doc block;
  - compare `@param` names with the function signature (including `self`,
    dotted/colon definitions and `function M.foo(...)`, `local function`, and
    `x = function(...)` forms already matched by `LUA_FUNCTION`);
  - require typed tags when the signature has parameters or a return, allowing
    an explicit side-effect-only opt-out;
  - reject unknown type tokens against the documented vocabulary;
  - validate `@module` against the file path.
- Keep JS/MJS behaviour unchanged in this phase: the JSDoc checker still
  verifies structure only. A separate JS phase can follow after v1.0.0.
- Add failures-first fixtures (deliberately missing, misnamed and untyped tags)
  proving the checker fails before the fix; gate those fixtures with a Node
  test that does not launch Neovim.
- Fix findings in waves; `make docs-check` must stay green after each wave.

**Exit:** stricter `make docs-check` green over all non-vendored files; the
failures-first fixture fails against the pre-change checker; `NO_COLOR=1 make
verify` and `git diff --check` green.

## Phase 2 — Annotate core modules

Wave 1 (public contract, before the tag): `lua/strdl/init.lua`, `api.lua`,
`config.lua`, `session.lua`, `eval.lua`, `events.lua`, `health.lua`,
`health_report.lua`, `runtime/protocol.lua`, `runtime/init.lua`,
`runtime/headless.lua`, `visual.lua`.

Wave 2 (executed after wave 1): the remaining 142 non-vendored `.lua` files,
including test, harness, advisory and script files. Their legacy `-- @` tags
were converted to `---@`, type-first `@param` tags were normalised to name-first
order, `[name]` optional markers were replaced by `type|nil` unions where the
type already allowed nil, module names were reconciled with their file paths,
and 198 void helpers gained explicit `@return nil` tags. Typed enforcement now
applies to every non-vendored Lua file. The JS/MJS part of the wave checks that
documented `@param` names agree with function signatures as a set; 13 stale or
destructuring-related tags were corrected across JSDoc blocks. JSDoc type-token
validation remains out of scope.

Each wave updates doc blocks in the same change as any signature change, per
`AGENTS.md`, and records the `make docs-check` count.

**Exit:** all non-vendored Lua files typed and gated; JSDoc `@param` name
agreement checked; any deferred item recorded as outstanding work in
`ROADMAP.md` under R-98.

## Phase 3 — Post-v1.0.0 advisory tooling (approval-gated)

- **Done (documentation only):** [ADR-0050](../../adr/0050-typed-lua-tooling.md)
  evaluates LuaLS CLI `--check`, StyLua, Selene and Luacheck against necessity,
  licence, compatibility, security posture and maintenance cost. It recommends
  LuaLS `3.19.4` (MIT) as a future advisory job and defers the others, with
  StyLua and Selene rejected for v1.0.0 on MPL-2.0 licence and churn grounds.
- Run LuaLS in an opt-in `continue-on-error` CI job and measure the initial
  diagnostic count. Do not gate on it until findings are triaged and approved.
- Decide whether generated HTML API docs add value beyond `doc/strdl.txt`.

**Exit:** ADR accepted; no new dependency in the required gate without explicit
operator approval.

## Risks and limitations

- A stricter checker can reject existing informal type spellings. The
  vocabulary is deliberately seeded from current usage, but a sweep is still
  required and may touch many files.
- Signature parsing in plain JavaScript cannot match every Lua construct
  (varargs `...`, multiple returns, metatables). The checker validates
  structural
  agreement, not semantic truth; LuaLS in Phase 3 is the deeper check.
- Like the pre-existing checker, only top-level function definitions match the
  detection pattern; indented local helpers inside other functions are not
  inspected. Their tags were converted by the wave-1 sweep, but future nested
  helpers need editor or Phase 3 tooling for enforcement.
- `.luarc.json` affects contributor editors only. A clean editor experience is
  not evidence that CI type-checks anything.
- Local Lua version and `VIMRUNTIME` observations are machine-specific; only
  values printed by CI are recorded as release evidence.

## Evidence to record

- Commands and results: `node scripts/check-doc-comments.mjs`, `make syntax`,
  `NO_COLOR=1 make verify`, `git diff --check`, CI run ID and matrix.
- Before/after file and function counts reported by `docs-check`.
- The failures-first fixture output showing the stricter checker rejects the
  bad cases.
- Any deferred tool decision and its ADR.

### Recorded for phases 0–2 wave 1 (2026-12-16)

- `STRDL_HELPER_TESTS=doc-comments node tests/helper/run.mjs` — 8 passed, 0
  failed. Each negative fixture is accepted with `typed=false` and rejected with
  `typed=true`, demonstrating that the new rules cause the failure.
- `node scripts/check-doc-comments.mjs` — green over 250 files after the twelve
  wave-1 modules were converted to `---@tag` form and their signatures and type
  tokens were reconciled.
- The wave-1 conversion added 16 explicit `---@return nil` tags to void helpers
  and normalised 41 legacy type-first `---@param` tags to name-first order.
- `NO_COLOR=1 make verify` result and the CI run ID are recorded in
  [`TEST_PLAN.md`](../../TEST_PLAN.md) after the final gate run.

### Recorded for wave 2 (2026-12-16)

- The sweep converted tags in 142 Lua files, swapped 498 type-first `@param`
  tags, normalised optional markers in 10 files, reconciled 10 test module
  names, fixed 6 signature mismatches and inserted 198 `@return nil` tags.
- A pure-source scan of all 142 files under typed rules reports zero problems
  before the scope was widened; `node scripts/check-doc-comments.mjs` is green
  over the full tree afterwards.
- `make syntax` parses all 154 Lua files cleanly after the sweep.
- The JSDoc name check was gated with four additional failures-first cases;
  13 stale tags across `runtime-helper/protocol.mjs`,
  `scripts/visual-matrix.mjs`
  and the opt-in integration scripts were reconciled with their signatures.
- Phase 3 measurement: pinned LuaLS `3.19.4` was provisioned in
  `/tmp/opencode/luals` with sha256 verification after approval.
  `--checklevel=Error` found no problems (exit `0`); `--checklevel=Warning`
  initially found 1818 problems in 95 files (exit `1`). Defining aliases in
  `types/strdl.lua` and migrating callback annotations to `callback` /`fun(...)`
  reduced this to 1106, then 1043 after `---@class` fixes, in 78 files. Full
  triage and the decision not to add a job yet are in
  [ADR-0050](../../adr/0050-typed-lua-tooling.md).
