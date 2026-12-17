# ADR-0032: Strdl Editor Engine as internal Neovim-native infrastructure

- **Status:** Accepted
- **Date:** 2026-12-08
- **Implementation:** Complete. The six phases R-45–R-50 are recorded as Done in
  [`../archive/ROADMAP-2026-12-09.md`](../archive/ROADMAP-2026-12-09.md).
  R-70 consumes the Engine's decorations through `source_map`; no second
  decoration framework was introduced.

## Context

Editing, evaluation, and visual features in `strdl.nvim` are implemented as
separate integrations. Decoration and namespace handling is spread across eval
marks (`strdl_eval`), inline virtual lines (`strdl_visual_inline`), the native
renderer (`strdl_visual_native`), and LSP diagnostic namespaces. Each feature
builds its own scratch buffer or float, and hover/signature help are plain
`vim.lsp.buf.*` bindings. There is no shared ownership, layering, or lifecycle
contract for decorations and interactions.

CodeMirror 6 offers useful ideas for extensibility, decorations, and contextual
interactions, but embedding it would require a browser-based editor and a new
dependency. That would conflict with the project's native-editing, terminal,
keyboard-driven, and no-visible-browser principles (ADR-0002, ADR-0008). The
plugin also needs a shared foundation before runtime events can be highlighted
against their source code in future visualizations.

## Decision

1. Add a **Strdl Editor Engine** as a first-class internal subsystem of
   `strdl.nvim`, not a separate plugin. Reimplement valuable CodeMirror 6
   *capabilities*, not CodeMirror itself. No CodeMirror package, no browser
   editor, and no new dependency.
2. Use native Neovim APIs: extmarks, namespaces, buffer/window APIs, floating
   windows, virtual text and virtual lines, autocommands, user commands, and
   Lua callbacks. Preserve native editing, terminal rendering, keyboard
   workflow, colorschemes, and the existing plugin ecosystem.
3. Keep ownership boundaries explicit. The Editor Engine owns rendering
   primitives, decorations, interactions, and reusable UI helpers. LSP,
   Tree-sitter, Inspector, Formatter, and Runtime remain authoritative for
   language intelligence, syntax, Strudel inspection, formatting, and playback.
   The Visualization subsystem consumes editor APIs and must not build a second
   decoration framework. No second parser or semantic engine is introduced.
   The Formatter provider is an adapter over capability-gated LSP formatting,
   not the shim rejected by R-31; the Inspector provider reuses LSP
   hover/completion data and does not revive the deferred Atlas work in R-32.
4. Centralize decorations behind a namespace-ownership and extmark API with
   priorities, layering, virtual text/lines, incremental and batched updates,
   and deterministic cleanup on buffer deletion/unload, window closure,
   disabling, and `VimLeavePre`. A provider never manipulates another
   provider's decorations.
5. Use a provider architecture with explicit interfaces, independent
   registration, and explicit lifecycle (register/start/stop/unregister).
   Follow the existing `headless|custom|noop` precedent: Node-style
   `callback(err, result)` methods and `subscribe_events` returning an
   unsubscribe closure. Provider failures are explicit; optional providers may
   be absent. Interfaces are designed against actual needs, not speculation.
6. Keep configuration minimal and opt-in, validated through the existing
   `config.lua` conventions, with no implicit install, download, or build
   (ADR-0023).
7. Treat **source mapping as a prerequisite** for runtime visualization.
   Eval metadata already carries `source_range`, but normalized pattern events
   do not expose source locations. Inspect Strudel's runtime and parser first;
   do not assume the events are sufficient. If extra mapping is needed, it is a
   shared Strudel intelligence capability, not isolated per-visualization
   logic. Phase 5 (R-49) cannot be complete until the strategy is recorded.
8. Implement incrementally as R-45–R-50. Existing modules stay authoritative
   and the proposed directory tree is a conceptual target, not an instruction
   to restructure the repository up front. This ADR unblocks Phase 1 only.

## Consequences

- A new internal module surface and a small set of opt-in config keys are
  added; both must stay minimal and documented.
- Existing visual renderers keep ownership of their user-facing output. The
  engine centralizes primitives and lifecycle, not the visuals themselves.
- Tests begin in `tests/unit/editor_spec.lua`, which the existing `unit` layer
  discovers automatically. A dedicated `tests/editor/` layer requires updating
  `tests/run.sh`, the `Makefile` layer list, and `docs/TEST_PLAN.md`. Fakes
  mirror the contracts in `docs/PLUGIN_SKELETON.md`, and every layer keeps a
  helper-absent path (`runtime.enable = false`, `provider = 'noop'`).
- Updates use safe event-loop scheduling (the existing `vim.in_fast_event()`
  guards) and batched extmark changes. Timing budgets stay advisory and are
  measured before optimization (ADR-0028); runtime visualization must not
  interfere with live audio.
- The main risk is scope creep into parsing, language intelligence, or editor
  emulation. The ownership boundaries, per-phase exit criteria, and the
  requirement for a new ADR for further architectural changes contain it.
- No feature is implemented merely because it appears in the roadmap; each
  candidate needs a concrete use case and evidence.

## Alternatives considered

- **Embed CodeMirror 6 or a browser-based editor:** rejected because it adds a
  dependency, breaks terminal/native editing, and conflicts with the
  no-visible-browser principle (ADR-0008).
- **Ship the engine as a separate plugin:** rejected because shared
  decoration, interaction, and lifecycle infrastructure belongs inside
  `strdl.nvim`.
- **Let each subsystem own its own decorations and floats:** rejected because
  it causes namespace collisions, stale extmarks, and inconsistent cleanup.
- **Build a new parser, semantic engine, or formatter shim:** rejected because
  Tree-sitter and the published LSP are authoritative (R-20, R-30, R-31).
- **Implement all six phases at once:** rejected in favor of verifiable phases
  with recorded exit criteria.
- **Assume runtime events already contain source locations:** rejected because
  it is unverified; investigation comes first.

## Related decisions

- [ADR-0007](0007-published-lsp-v1-contract.md) — published LSP v1 contract.
- [ADR-0009](0009-in-neovim-visual-pipeline.md) — visual pipeline baseline.
- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` protocol.
- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — eval/API parity.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — visual
  sources, windows, and accessibility.
- [ADR-0023](0023-opt-in-tooling-bootstrap.md) — opt-in provisioning.
- [ADR-0024](0024-v1-api-stability.md) — API stability tiers.
- [ADR-0026](0026-privacy-and-security-boundaries.md) — privacy boundaries.
- [ADR-0028](0028-visual-performance-and-export-decisions.md) — advisory
  budgets.
- [`../ROADMAP.md`](../ROADMAP.md) — R-31, R-32, R-39–R-44, and R-45–R-50.
