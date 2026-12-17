# ADR-0051: Built-in snippets from the official Strudel docs

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

`:StrdlSnippets` scanned only `snippets.dirs`, whose default is empty. The
shipped `snippets/` directory was never registered, so a fresh installation
always reported "no snippets found" even though example files existed. Users
also asked for real, usable content sourced from the official Strudel docs,
including sample-map examples, instead of an empty picker.

Fetching docs or examples when the picker opens would add a network dependency
to a tool used during performances and conflicts with the rule that setup and
the required test gate stay offline and deterministic (ADR-0023).

## Decision

- The plugin's own `snippets/` directory is discovered by default, prepended to
  the configured roots. `snippets.builtin = false` hides it. The directory is
  resolved from the module's source path, so plugin-manager layouts work.
- Shipped files are plugin data, like `queries/` and `doc/`: they bypass the
  `trust_external` policy. User and project directories keep the existing
  `warn` / `deny` / `allow` rules.
- The built-in library consists of short patterns adapted from the official
  documentation at <https://strudel.cc/>. Each file has a `// Source:` comment
  naming the page and the group is indexed in `snippets/README.md`.
- Entries using official sample-map URLs are tagged `network` and say in their
  descriptions that evaluation fetches audio. No pick action evaluates or
  fetches; evaluation remains an explicit user action.
- Built-in ids are `snippet:builtin/<relative-path>` so recents stay portable
  across machines.

## Consequences

- The picker is useful immediately after installation, offline for all
  preloaded-sound entries.
- Provenance is auditable per file; no showcase tracks by individual
  contributors are copied.
- Network sample-map snippets can fail when offline; that is reported by the
  runtime, and the picker itself never touches the network.
- One boolean config key and one validation rule were added without changing
  `config_version` (additive, backward compatible).

## Alternatives considered

- **Fetch docs/examples at picker time:** rejected as a network dependency in
  a performance tool and contrary to the offline test gate.
- **Copy full showcase tracks:** rejected because the docs warn that
  contributed examples and tracks carry separate licenses.
- **Leave built-ins opt-in via `snippets.dirs` :** rejected because it preserves
  the empty-picker bug.

## Related decisions

- [ADR-0011](0011-telescope-snippets-extension.md) — picker actions.
- [ADR-0018](0018-project-config-and-snippet-trust.md) — snippet trust model.
- [ADR-0023](0023-opt-in-tooling-bootstrap.md) — no installs or network from
  setup or the gate.
