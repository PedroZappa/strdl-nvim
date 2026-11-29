# ADR-0018: Project config and snippet trust

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

Projects need to share snippet directories, favorites, and sample locations,
but a project file must not become an arbitrary code-execution surface.
Snippet insertion must also remain predictable during a performance: no
implicit evaluation, no surprise buffer rewrites, and a single undo step.

## Decision

- A project may carry `.strdl/config.json`; it is data-only. Executable
  JavaScript, command strings, and code paths are rejected.
- Precedence is planned as built-in defaults < project config < explicit
  `strdl.setup(opts)` values. An explicit user choice always wins.
- Snippet metadata is planned as `{ path, name, description, tags }` with
  workspace-scoped recents and favorites. Indexing stays local.
- Paths outside configured snippet/sample roots require a trust warning
  before they are read. Trust is per session by default, never silent, and
  reported as a structured `StrdlLog` entry.
- Insertion is one undoable change with no auto-eval; undo restores the prior
  buffer state.
- A local sample root is bounded to the project directory and is used only
  for local sample resolution, never for remote fetching.

## Consequences

- Opening an untrusted project cannot execute project-supplied code.
- Trust decisions do not persist by default and can be re-evaluated per
  session.
- Recents/favorites are workspace data, not global state.
- Tests are planned for precedence, rejected keys, undo semantics, and
  out-of-root paths.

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
