# ADR-0018: Project config and snippet trust

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Projects need to share snippet directories, favorites, and sample locations,
but a project file must not become an arbitrary code-execution surface.
Snippet insertion must also remain predictable during a performance: no
implicit evaluation, no surprise buffer rewrites, and a single undo step.

## Decision

- A project may carry `.strdl/config.json`; it is data-only. Only
  `config_version`, `snippet_dirs`, `sample_root`, and numeric `audio` knobs
  are accepted; executable-style and unknown keys are rejected with structured
  `StrdlLog` entries. Unsupported versions are ignored non-fatally.
- Precedence is built-in defaults < project config < explicit
  `strdl.setup(opts)` values. An explicit user choice always wins, including
  after `workspace.reload()`.
- Snippet entries are `{ path, id, name, description, tags }` with stable
  `snippet:<workspace-relative>` ids and workspace-scoped recents/favorites.
  Indexing stays local; `-- @strdl` is accepted as a metadata alias.
- Project-supplied roots do not grant trust implicitly. Paths outside trusted
  roots require `workspace.accept_external(path)` (aliased as
  `workspace.trust(path)`) in the default `warn` mode; `deny` refuses them even
  with explicit acceptance and `allow` accepts them explicitly. Accepting a
  directory also accepts files beneath it, and symlinks resolve before the
  trust comparison. Trust is per session, never silent, and reported as a
  structured `StrdlLog` entry.
- Insertion is one undoable change with no auto-eval; undo restores the prior
  buffer state.
- Recents are capped at 20 and favorites at 100. They are versioned and stored
  under `stdpath('data')/strdl/workspace/` with `workspace.store_state = false`
  as the explicit opt-out.
- A local sample root is resolved relative to the project root and is used only
  for local sample resolution, never for remote fetching. Sample entries use
  stable `sample:<workspace-relative>` ids and share the snippet picker.

## Consequences

- Opening an untrusted project cannot execute project-supplied code.
- Trust decisions do not persist and are re-evaluated per session.
- Recents/favorites are workspace data, not global state, and can be disabled
  entirely.
- Deterministic tests cover precedence, rejected keys, undo semantics,
  out-of-root paths, state opt-out, and local sample browsing.

## Alternatives considered

- Executable project config: rejected as a security and safety risk.
- Global-only configuration: rejected because shared projects need local
  data.
- Silent trust of all paths: rejected because snippet paths may point outside
  a workspace.

## Related decisions

- [ADR-0011](0011-telescope-snippets-extension.md) — picker actions.
- [ADR-0012](0012-explicit-autoplay-consent.md) — per-session consent pattern.
- [ADR-0013](0013-versioned-helper-protocol.md) — data-only migration.
- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — no auto-eval on pick.
