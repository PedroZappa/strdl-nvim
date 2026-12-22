# ADR-0040: Native Strudel resource sidebar

- **Status:** Accepted (2026-12-09). The `enable = false` default below was
  superseded by [ADR-0043](0043-tabbed-native-sidebar.md) on 2026-12-10; the
  sidebar is now enabled by default. Phases are tracked in
  [`../STRDL_SIDEBAR_PLAN.md`](../archive/plans/STRDL_SIDEBAR_PLAN.md).
- **Date:** 2026-12-09
- **Decision needed:** whether to add a right-hand, Neovim-native sidebar that
  gathers reference, resources, and live-set status, and whether to build it
  ourselves instead of depending on neo-tree.nvim or sidebar.nvim.

## Context

ADR-0039 added 451 entries of offline `@strudel/reference` data, reachable only
through an opt-in editor hover provider. `K` still calls `vim.lsp.buf.hover`
directly, so the data is hard to discover and there is no browse/search surface.
The user wants a web-REPL-like right sidebar where Strudel references and
resources can be reached, prioritising fast recall of syntax and examples.

Surveyed options:

- `neo-tree.nvim` (MIT) supports custom sources and `position = right`, but
  requires `plenary.nvim` and `nui.nvim` and a source adapter (`setup`,
  `navigate`). A custom source would add more integration code than the flat
  catalogue itself.
- `sidebar.nvim` advertises alpha status and no top-level `LICENSE` was found.
- `nvim-tree` /`oil` are file-system tools; `outline` /`aerial` are LSP symbol
  views; neither fits arbitrary resource data.

## Decision

1. Build a native right-hand sidebar as a named scratch buffer
   `strdl://sidebar` with filetype `strdl-sidebar`, following the tutorial and
   dashboard buffer conventions. No third-party plugin is required.
2. Originally keep it opt-in: `reference.sidebar.enable = false`, `width`
   (default 40). Superseded by ADR-0043: the default is now `true`.
   and `follow_cursor` (default false). Command `:StrdlReference [word]` opens,
   toggles, or pins a word. No default mapping is added.
3. Sections: **Current** (pinned word with signature and one example),
   **Reference** (categorised function catalogue), **Resources** (thin links to
   tutorial, dashboard, snippets, samples, visuals, info/health, and help), and
   **Live set** (status and recent evals). Selecting a function opens its full
   doc; copying an example targets a scratch buffer and never auto-evaluates.
4. The sidebar reads `strdl.reference` directly and does not depend on the
   editor engine, LSP, browser, network, or `strdl/1`. It uses its own buffer
   namespace and cleans up on close, disconnect, and `VimLeavePre`.
5. An optional neo-tree source is deferred; it would need its own ADR and an
   explicit decision before any code.

## Alternatives considered

- **neo-tree custom source:** richer tree UI, but three new dependencies and an
  adapter; rejected as the default for a mostly static catalogue.
- **sidebar.nvim custom sections:** simple section API, but alpha status and
  unclear license provenance; rejected.
- **File explorers / symbol outlines:** wrong data model; rejected.

## Consequences

- New Lua module, config keys, command wrapper, and deterministic buffer tests.
- Small additive `strdl.reference` API (`entries`, `categories`) and a generator
  `category` field; regenerate the dataset with the existing opt-in target.
- Docs and changelog must describe the sidebar, its opt-in gate, and the
  explicit no-evaluation rule for examples.
- No new dependency, visible browser, network access, protocol change, or
  default mapping.

## Acceptance criteria

- ADR accepted before implementation; no plugin install occurs.
- Sidebar opens on the right without taking focus and cleans up on all
  documented teardown paths. The original off-by-default decision was
  superseded by ADR-0043 (2026-12-10).
- Sections render from real data with bounded counts; filter, doc, and
  example-copy actions never mutate the composition buffer or auto-evaluate.
- `NO_COLOR=1 make check` and `make verify` stay green; new tests cover
  rendering, actions, config validation, and disabled mode.

## Related decisions

- [ADR-0032](0032-strdl-editor-engine.md) — editor engine boundaries are not
  changed; the sidebar is a standalone UI like tutorial/dashboard.
- [ADR-0039](0039-offline-strudel-reference-data.md) — data source.
- [`../STRDL_SIDEBAR_PLAN.md`](../archive/plans/STRDL_SIDEBAR_PLAN.md) — phases.
