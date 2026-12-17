# ADR-0001: Name the plugin `strdl.nvim`

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The repository was started as `strudel-nvim`. Strudel's community guidance
discourages unofficial projects from using the full "strudel" name, and an
existing community integration already uses `gruvw/strudel.nvim`. A distinct
identity avoids confusion and command/module collisions.

The filetype and grammar language should still be `strudel`: that is what the
LSP smoke client uses and what the upstream query directory expects.

## Decision

Name the project **`strdl.nvim`**:

- Lua module: `require('strdl')`
- Commands: `:Strdl*`
- Health check: `:checkhealth strdl`
- Help file: `doc/strdl.txt`
- Autocommands: `Strdl*`
- Canonical filetype remains `strudel`; `.strdl` is an alias extension.

## Consequences

- The plugin is clearly distinguishable from `gruvw/strudel.nvim`.
- Documentation must state that the project is unofficial and not endorsed by
  Strudel maintainers.
- Filetype/query names intentionally differ from the plugin name; health checks
  and docs must explain this.
- No need to fork or rename an existing project.

## Alternatives considered

- Keep `strudel.nvim`: rejected due to name collision and upstream guidance.
- Fork/collaborate with `gruvw/strudel.nvim`: rejected for now; its CDP approach
  remains prior art.
- Other names (`hap.nvim`, `cyclist.nvim`, `algorave.nvim`): less discoverable.

## Related decisions

- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — canonical API/command
  names.
- [ADR-0017](0017-linux-macos-first-release-platforms.md) — first-release
  platforms.
