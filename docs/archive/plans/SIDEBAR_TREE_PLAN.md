# R-92 — Neo-tree-like native sidebar: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** roadmap R-92; design authority
[ADR-0047](../../adr/0047-neotree-like-native-sidebar.md). No new dependency is
authorized. This plan extends the native sidebar delivered by R-63/R-84; it
does not reopen ADR-0040 or ADR-0043's rejection of a neo-tree custom source.

**Status:** Done (2026-12-15). Phases 1–3 are implemented with passing
deterministic checks; Phase 4 documentation is updated and the validation
results are recorded in [`TEST_PLAN.md`](../../TEST_PLAN.md). The manual sidebar
checklist was executed on 2026-12-15 with all S001–S030 cases passing, so R-92
is Done.

## Mapping to the roadmap

| Item | Role | State |
| --- | --- | --- |
| R-92 | Owns this work (tree, extras, window QoL) | Done (2026-12-15; manual checklist passed) |
| ADR-0047 | Design authority and approval gate | Accepted (2026-12-12) |
| R-73 / R-84 | Existing sidebar content and tab work | Done (2026-12-15) |
| ADR-0040 / ADR-0043 | Native sidebar, no third-party dependency | Accepted dependencies |

## Phase 0 — Governance (exit: ADR + roadmap + plan exist)

- ADR-0047 accepted and indexed; R-92 added with problem, outcome, dependencies,
  and exit criteria.
- No install, network call, protocol change, or code change.

## Phase 1 — Tree model for patterns (depends on Phase 0)

**Files:** `lua/strdl/sidebar.lua`, `tests/unit/sidebar_spec.lua`.

1. Build a bounded node tree from the discovered `.strudel` /`.strdl` paths:
   `{ id, name, type = 'directory'|'file', children, expanded }`.
2. Keep expansion state in module state, keyed by node id, preserved across
   `R` refresh and section switches.
3. Render depth-first with indent and a disclosure glyph; map `node_at[line]`
   for directories and `file_at[line]` for files.
4. `<CR>` /`o` toggle a directory; `h` /`l` collapse/expand; `<Tab>` stays the
   section-switch key; file rows still open in the code buffer and never
   evaluate.
5. Cap visible rows and show a bounded "... N more" row.

**Exit:** deterministic tests fail on pre-change code for tree rendering,
expansion persistence, bounded output, and no-evaluation.

## Phase 2 — Explorer extras (depends on Phase 1)

**Files:** `lua/strdl/sidebar.lua`, `tests/unit/sidebar_spec.lua`.

1. Text icons from a small built-in type/extension table with ASCII fallback;
   no icon plugin or font assumption.
2. Git status through one fakeable local adapter (`git status --porcelain
   -uall`), `pcall` -wrapped, empty on failure or non-repository, never network.
3. Diagnostics markers via `vim.diagnostic.get(bufnr)` for open buffers only;
   document that unopened files have no diagnostics.
4. Preview reuses the existing hover float for pattern rows.

**Exit:** tests stub the git adapter and assert bounded output, graceful
failure, no network call, and the documented diagnostics limitation.

## Phase 3 — Window QoL (depends on Phase 1)

**Files:** `lua/strdl/sidebar.lua`, `tests/unit/sidebar_spec.lua`.

1. Store `state.origin_win` on open; restore focus on close/`WinClosed` when
   the window is still valid.
2. Verify with a headless test whether `<CR>` on a file currently opens in the
   sidebar window; fix it to open in the origin/code window.
3. Set `winfixwidth` on the sidebar window; keep `state.width` and
   `WinResized` session-scoped persistence.
4. Toggle preserves section, filter, and pinned word.

**Exit:** tests assert focus restoration, code-window file opening, width
stability, and state preservation across toggle.

## Phase 4 — Verification and documentation (depends on Phases 1–3)

- Extend `tests/unit/sidebar_spec.lua`, `api_spec.lua`, and `config_spec.lua`
  with failures-first assertions.
- Update `docs/USER_MANUAL.md`, `doc/strdl.txt`, `docs/TEST_PLAN.md`,
  `CHANGELOG.md`, `docs/ROADMAP.md` (R-92), and the manual sidebar checklist.
- `NO_COLOR=1 make verify`, `git diff --check`, and a headless session smoke.
- Record validation results and limitations in `TEST_PLAN.md`.

## Validation (2026-12-12)

- Failures-first: `NO_COLOR=1 sh tests/run.sh tests/unit/sidebar_spec.lua`
  before implementation — 13 passed, 3 failed (16 checks).
- After implementation: the same command — 16 passed, 0 failed.
- Manual notes S002/S004: two more failures-first regressions — 15 passed,
  2 failed; after the fixes — 17 passed, 0 failed.
- Full gate: `NO_COLOR=1 make verify` — 497/497 checks across 53 specs, Lua
  syntax clean, whitespace clean, health report green. `git diff --check` was
  clean.
- Opt-in manual runs on 2026-12-12: the first recorded S001–S004 (3 pass,
  0 fail, 0 skip, 2 note); the second recorded all 22 cases (18 pass, 2 fail,
  2 skip, 7 note). S007's `E5101` timer error and S011's recursive mouse click
  were reproduced headlessly and fixed with failures-first regressions. Open
  notes (S003/S005/S013/S014/S015/S016/S021) and skips (S005/S015) were
  resolved in later passes; the 2026-12-15 walk recorded in `TEST_PLAN.md`
  closes R-92 with all cases passing.

## Deviations from ADR-0043

- ADR-0043 made `<CR>` on a reference row a no-op because the hover already
  showed the detail. The manual checklist asked for the opposite: hover now
  previews the full doc and `<CR>` opens it in the code window. `i` inserts the
  first example at the code cursor instead of copying it to a scratch float.
  No dependency, protocol, or configuration behaviour changed with this swap.

## Non-goals

- neo-tree / nui / plenary dependency or custom source (ADR-0047 alternatives).
- Network fetches, caching, or registering sample maps; no new consent path.
- Config persistence or project-config mutation.
- New protocol fields, telemetry, visible browser, or default mapping.
- "No other buffer may take over the sidebar window" guard (needs its own ADR).
