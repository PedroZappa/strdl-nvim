# ADR-0047: Neo-tree-like native sidebar — tree, explorer extras, window QoL

- **Status:** Accepted (2026-12-12).
- **Date:** 2026-12-12.
- **Decision needed:** whether the native `strdl://sidebar` should gain
  hierarchical expand/collapse, file-explorer-style extras, and better window
  behaviour without introducing a third-party UI dependency.

## Context

[ADR-0040](0040-strudel-resource-sidebar.md) built the native right-hand
sidebar and explicitly deferred a neo-tree custom source;
[ADR-0043](0043-tabbed-native-sidebar.md)
delivered the five-tab version and rejected neo-tree again as "three new
dependencies, a license audit, and an ADR superseding ADR-0040's no-dependency
decision. Rejected without explicit approval." The shipped sidebar
(`lua/strdl/sidebar.lua`) already has a tab row, a resizable right-side split,
line-index activation, and an LSP-style hover placed left of the split.

The user now wants a sidebar that looks and behaves more like neo-tree:
expand/collapse trees, explorer extras (icons, git status, diagnostics marks,
preview), and better window quality of life. Research on 2026-12-12 confirmed:

- plenary.nvim is a utility library whose `popup` /`window` UI modules are WIP
  and which is no longer actively maintained; it is not a UI foundation.
- nui.nvim is the UI library neo-tree actually uses.
- A neo-tree custom source would add neo-tree + nui + plenary and an adapter,
  and would export sidebar state into another plugin's lifecycle.

## Decision

1. Keep the native `strdl://sidebar` scratch buffer, filetype `strdl-sidebar`,
   right-side non-focusing placement, and no third-party dependency. No plugin
   is vendored, installed, or loaded from `setup()` or the test gate.
2. Replace the flat `patterns` file list with a bounded hierarchical node model
   (`id`, `name`, `type`, `children`, `expanded`). Expansion state survives a
   refresh. `<CR>` /`o` toggle directories; `h` /`l` collapse/expand; `<Tab>`
   remains the section-switch key; selecting a file still opens it in the code
   buffer without evaluating it. On 2026-12-13 the top row also gained
`<Left>` /`<Right>` tab selection on that row with `<CR>` confirmation, and
`##` section headers gained an accent highlight (both implemented locally with
no new dependency); `<Tab>` remains the direct section-switch key.
3. Add explorer extras with no new dependency:
   - text icons from a small built-in type/extension table with an ASCII
     fallback, so no icon plugin or font assumption is introduced;
   - git status from a single local `git status --porcelain -uall` call behind
     a fakeable adapter, `pcall` -wrapped, with an empty result on failure or in
     a non-repository; never any network call;
   - diagnostics markers from `vim.diagnostic.get(bufnr)` for files currently
     open in buffers only — unopened files have no LSP diagnostics, and this
     limitation is documented rather than masked;
   - preview reuses the existing hover/preview float for pattern rows instead
     of adding a second window.
4. Window quality of life: remember the origin window on open and restore focus
   to it on close/`WinClosed`; set `winfixwidth` so other splits do not shrink
   the sidebar; verify and ensure `<CR>` on a file opens in the code window, not
   the sidebar window; preserve section, filter, and pinned word across a
   close/reopen toggle. Width remains session-scoped and resizable.
5. Do **not** add a "no other buffer may take over this window" guard by
   default. That behaviour needs its own decision because it can interfere with
   legitimate `:edit` commands from the sidebar.

## Alternatives considered

- **neo-tree custom source:** rejected again; three dependencies (one now
  unmaintained), an adapter, license audit, and an ADR reversing ADR-0040.
- **nui.nvim alone:** the smallest credible escalation and MIT licensed, but a
  new dependency is not justified if native APIs meet the requirement.
- **plenary.nvim:** wrong tool (utility library, WIP UI modules, unmaintained).
- **Telescope / snacks picker / fzf-lua:** modal pickers, wrong interaction
  model for a persistent panel; Telescope already serves `:StrdlReference`.
- **dressing.nvim:** archived; only decorates `vim.ui.*`.
- **edgy.nvim:** orchestration only, with documented resize/flicker limits.

## Consequences

- No new config keys, dependency, plugin install, network path, protocol field,
  telemetry, or default mapping.
- `lua/strdl/sidebar.lua` gains a node tree, a fakeable git adapter, and focus
  handling; all output stays bounded and local.
- `tests/unit/sidebar_spec.lua` gains failures-first coverage for tree state,
  bounded output, no evaluation, graceful git failure, no network calls, and
  focus restoration.
- `docs/USER_MANUAL.md`, `doc/strdl.txt`, `docs/TEST_PLAN.md`, `CHANGELOG.md`,
  and `docs/ROADMAP.md` (R-92) record the new surface.

## Acceptance criteria

- ADR-0047, R-92, and
  [`../SIDEBAR_TREE_PLAN.md`](../archive/plans/SIDEBAR_TREE_PLAN.md)
  exist before code is written; nothing is installed or downloaded.
- Tree expansion persists across `R`; file selection opens without evaluation;
  all sections stay bounded.
- Git status is a single local, fakeable call that fails soft; diagnostics are
  limited to open buffers and documented as such; no network call is added.
- Closing the sidebar restores focus to the origin window; `winfixwidth` is
  set; `<CR>` on a file opens in the code window.
- `NO_COLOR=1 make verify` and `git diff --check` are green.

## Related decisions

- [ADR-0040](0040-strudel-resource-sidebar.md) — native sidebar, neo-tree
  source deferred.
- [ADR-0043](0043-tabbed-native-sidebar.md) — tabbed sidebar, neo-tree source
  rejected without approval. This ADR does not reverse that rejection.
- [`../SIDEBAR_TREE_PLAN.md`](../archive/plans/SIDEBAR_TREE_PLAN.md) —
  implementation phases.
