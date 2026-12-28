# Plan: read Strudel guides from MCP in Neovim

**Status:** Phase 3 implemented and Phase 4 operator verdicts recorded
2026-12-26: R-137 is Done (11/11, M001–M011, 0 skip, 0 note). The JSONL logs
are operator-held and gitignored; evidence is recorded in `TEST_PLAN.md` and
`docs/archive/ROADMAP-2026-12-26-r137.md`. This document is a task handoff,
not a competing source of truth; see `../AGENTS.md` §2 for the authoritative
document table.

Feed this file to the `strdl.nvim` agent after Phase 2 passes in
[`../../strudel-mcp/docs/development/GUIDE_DOCS_HANDOFF.md`](../../strudel-mcp/docs/development/GUIDE_DOCS_HANDOFF.md).

## Goal

Let Neovim read full Strudel guide/prose documentation from `strudel-mcp` via
`resources/read`, surfaced through an opt-in command, with no duplicate Lua
copy of the docs.

## Context

- `lua/strdl/mcp.lua` is the opt-in `strudel-mcp` stdio client; it currently
  implements only `tools/call` for `strudel_lookup` and `strudel_inspect`.
- `lua/strdl/commands.lua` renders `mcp_lookup_lines` as bounded summary lines
  (`id`, `name`, `entity_type`, `score`, `verification`, `summary`), with no
  full prose view.
- Config is `editor.mcp` (`enable = false`, `command = false`,
  `timeout_ms = 5000`) in `lua/strdl/config.lua`; the offline reference
  (ADR-0039) remains the deterministic default.
- `strudel-mcp` exposes `resources/list`, `resources/read` and
  `strudel://atlas/entities/{id}` returning full `DocEntry` JSON, including
  description, details, examples, sources and attribution.
- Mandatory in-code documentation: every non-vendored `.lua`, `.js` and `.mjs`
  file and named function needs LDoc `---` / JSDoc blocks per
  `docs/DOCUMENTATION_STYLE.md`; `make docs-check` is a required gate.

## Implementation tasks

1. Extend `lua/strdl/mcp.lua` with resource support using the existing job,
   queue, timeout and `fail()` conventions:
   - `M.list_resources(callback)` -> MCP `resources/list`
   - `M.read_resource(uri, callback)` -> MCP `resources/read`
   - `M.doc(id_or_uri, callback)` resolving a bare entity ID or alias to
     `strudel://atlas/entities/<id>`, validating length and characters, and
     returning bounded parsed text
   - explicit error codes for invalid URI, timeout, protocol error,
     `resource_not_found` and server unavailable; never swallow failures
2. Add `:StrdlMcpDoc <id|uri>` in `lua/strdl/commands.lua` and expose it
   through `lua/strdl/api.lua`. Render a bounded, readable float or reuse the
   sidebar Reference panel, preserving attribution/source lines. Keep LSP `K`
   hover authoritative and untouched; do not evaluate code or mutate buffers.
3. Add deterministic fake-transport unit tests in `tests/unit/mcp_spec.lua`
   for `resources/list`, `resources/read`, happy path, malformed JSON,
   timeout, missing resource and command parsing. Every layer keeps a
   helper-absent path; no real MCP binary in the test gate.
4. Update `doc/strdl.txt`, `docs/COMMANDS.md`, `docs/MCP_MANUAL.md` and
   `docs/PLUGIN_SKELETON.md` if command/API surface changes. Add an ADR only
   if the decision materially changes architecture or config.

## Boundaries

- No new mandatory dependency, no network fetch, no install from `setup()` or
  required gates; keep `editor.mcp` opt-in.
- Do not vendor Atlas data into Lua or duplicate the offline reference
  dataset.
- Follow `AGENTS.md` §4.1 doc blocks, §5 testing, §9 per-command Git approval.
- Markdown prose stays within 80 columns (`make md-width-check`).

## Exit criteria

Report exact commands and results:

- `NO_COLOR=1 make check` and `NO_COLOR=1 make verify`
- `tests/run.sh` green, including the new MCP resource specs
- `make docs-check` and `make types-check` green

## Operator end-to-end verification (opt-in, outside the gate)

```sh
STRDL_MCP_COMMAND=/abs/path/to/strudel-mcp/target/release/strudel-mcp \
  make mcp-manual
```

Then in a real dev session check `:StrdlMcpLookup`, `:StrdlMcpDoc <guide-id>`,
`K` hover, `editor.providers.reference` (ADR-0039) and `:checkhealth strdl`.
Record human verdicts in the wizard's JSONL log; separate environment skips
from real failures.

## Parent plan

[`../../PLAN_GUIDE_DOCS.md`](../../PLAN_GUIDE_DOCS.md)
