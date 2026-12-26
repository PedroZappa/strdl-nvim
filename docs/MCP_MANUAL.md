# MCP client integration (manual)

**Status:** opt-in, human-executed procedure; the latest operator walk passed
11/11 (M001–M011, 0 skip, 0 note) on 2026-12-26. The catalog, probe and wizard
are committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`, `make verify` and CI never run the wizard. The deterministic
structure checks live in `tests/helper/mcp-manual.test.mjs`.

## 1. Purpose

The deterministic gate proves the MCP client's wire behavior with an injected
fake transport. It cannot prove that a real `strudel-mcp` binary speaks the
same JSON-RPC contracts, that its Atlas lookups produce useful hits, that
`:StrdlMcpDoc` renders full guide prose with attribution, or that a Neovim user
still has a responsive editor while calls are in flight. This walk closes that
boundary.

The wizard does not install, download or build the server. The operator supplies
a locally available binary in `STRDL_MCP_COMMAND`; the probe configures only
`strdl.mcp`, never starts the audio runtime and never evaluates code. The
offline reference (ADR-0039) remains the deterministic default.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | fake-transport spec and inert `setup()` |
| T2 | lookup | 2 | real Atlas hits, then bounded filters |
| T3 | inspect | 2 | real parse tree, then invalid source diagnostics |
| T4 | failure and lifecycle | 3 | invalid input, missing binary, `stop()` |
| T5 | guide docs | 1 | full guide prose via `resources/read` and `:StrdlMcpDoc` |
| STRESS | concurrency | 1 | three queued lookups under editing |

Total: **11 cases**, complexity 1–11. The deterministic test asserts tier
order, increasing steps inside a tier, strictly increasing complexity and that
STRESS runs last. Do not skip ahead: an early failure makes later verdicts hard
to interpret. Every case's steps and repeatable commands are embedded as
comments in its generated `.strudel` buffer, so the instructions survive
Neovim's alternate screen. Cases that open Neovim put their in-editor commands
at the top of that buffer so they are visible without scrolling.

## 3. Prerequisites (explicit, one-time)

1. A locally built `strudel-mcp` binary. Building it is a separate, explicit
   operation in the sibling project; neither the wizard nor the gate does it.
2. `STRDL_MCP_COMMAND` set to the **actual executable path**, for example
   `/home/zedro/C0D3/STRUDEL/strudel-mcp/target/release/strudel-mcp`. A path to
   a directory or a non-executable file raises `E475` in Neovim; the client now
   reports it as `mcp_unavailable` rather than raising a Lua error, and the
   wizard warns before launching. An unset path makes real lookup/inspect cases
   print `MCP_WALK mode=setup ok=false reason=no_command`; record `skip`, not
   `fail`. M002 uses a placeholder path instead because it never spawns, so the
   inert-setup case can run without a local binary.
3. Neovim 0.11+ and the plugin on `runtimepath`, as provided by
   `scripts/dev-session.sh`. No LSP, parser, browser, network or audio device is
   needed for this walk.
4. M008 deliberately substitutes `/nonexistent/strudel-mcp`; do not replace it
   with a real path. A missing binary is the case being tested.
5. Confirm `:checkhealth strdl` still works before and after the walk.

A missing binary, an unresponsive local server or a slow machine gives `skip`,
not `fail`. A structured error that is never surfaced, a protocol exception, a
buffer mutation or a frozen editor is a real failure.

## 4. Procedure

From the repository root:

```sh
STRDL_MCP_COMMAND=/path/to/strudel-mcp make mcp-manual
```

M001 runs its deterministic spec command with inherited output. M002–STRESS
open an isolated Neovim dev session on the generated case buffer, not the demo
pattern: the wizard passes `STRDL_SESSION_FILE`, the selected probe mode as
`STRDL_MCP_MODE` and the server path as `STRDL_MCP_COMMAND`. The probe is loaded
with `:luafile` and an absolute path printed in the case buffer; `STRDL_ROOT`
is also exported so the probe resolves paths independently of Neovim's current
directory. Each mode prints one or more bounded `MCP_WALK` lines. Case details
print before the launch and again after it closes, because the alternate screen
can erase the first print.

M011 covers the Phase 4 guide-docs check: `MCP_WALK mode=doc` reads the full
entity via `resources/read`, then `:StrdlMcpDoc
concept.learn.accumulation.echo` renders a bounded, number-free float with
prose, `Sources:` and `Attribution:` lines. Also confirm LSP `K` hover is
unchanged and `:checkhealth strdl` is clean.

Useful flags:

```sh
node scripts/mcp-manual.mjs --list                    # list cases by tier
node scripts/mcp-manual.mjs --only M005 --run          # focus one case
node scripts/mcp-manual.mjs --tier T3 --run            # the inspect tier
node scripts/mcp-manual.mjs --resume --run             # skip earlier passes
node scripts/mcp-manual.mjs --no-launch --run          # record without launching
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch` and `[q]uit`.
A note may be attached to any case; a failed case asks for a short reason.
Relaunch re-runs the current case without advancing; with `--no-launch` it
repeats the details. Quitting early keeps the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/mcp-manual/results/` (gitignored). Records carry
`version: "strdl/mcp-manual/1"`, an ISO timestamp, `case_id`, `status` and
optional `note` / `title` / `tier`. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test never reads a human verdict as a pass condition.

## 6. Triage

- `fail`: reproduce with the focused `--only` command, then add a deterministic
  regression where possible. A missing local binary or a slow server is a
  `skip`, not a `fail`.
- `skip`: state the exact environment limitation in the reason. The agent
  separates environment skips from real failures when reading the log.
  `MCP_WALK ... reason=no_command` (for any requested mode) is an unset
  `STRDL_MCP_COMMAND`, never a client regression. For M002, the expected line is
  `mode=status enabled=true ready=false pending=0`; `:checkhealth strdl` only
  needs to succeed, since it has no MCP-specific health section.
- `M006` uses an unclosed `note("c3"` call. `strudel_inspect` is syntax-only, so
  an unknown function name produces zero parser diagnostics; that is expected
  and is not a client failure.
- `MCP_WALK ... err=mcp_tool_error` means the server answered with a structured
  tool error; check the printed reason before treating it as a client defect.
- `M011` resource failures map to `mcp_invalid_uri`, `resource_not_found`,
  `mcp_invalid_doc`, `mcp_doc_too_large` or `mcp_timeout`. A missing guide id is
  a server-side `resource_not_found`, not a client regression.
- `err=mcp_unavailable` with a valid command usually means the binary could not
  be spawned; check the path and its executable bit.
- A raw JSON-RPC stack trace, a modal prompt, a changed buffer or a frozen
  editor is a `fail` regardless of the printed mode.

After a human run, the agent reads the JSONL log, separates environment skips
from real failures, and records which checks a person actually executed.

## 7. Optional live editor context (ADR-0082)

`editor.mcp.context.enable = false` by default. Opt in to publish an
allow-listed snapshot of the active Strudel buffer (URI, version, UTF-16
cursor/selection, bounded excerpt, ≤ 50 diagnostics, timestamp) as a `0600`
atomic file at `editor.mcp.context.path` (or
`stdpath('run')/strdl-mcp-context.json`). Set `STRUDEL_MCP_CONTEXT_FILE` to the
same path when launching `strudel-mcp` to expose
`strudel://session/{buffer,selection,diagnostics}` and the
`diagnose_live_context` prompt to AI clients.

Writes are throttled to `editor.mcp.context.throttle_ms` (default 250 ms) with
a 15-second heartbeat; the server rejects snapshots older than 30 seconds.
No other files are read, no code is executed, and disabling the writer or
leaving Neovim removes the snapshot. The writer does not start the MCP client
and never replaces LSP `K` hover or the offline reference (ADR-0039).
