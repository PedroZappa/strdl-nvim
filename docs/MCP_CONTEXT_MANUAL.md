# MCP live editor context manual

**Status:** opt-in, human-executed procedure; not implemented as a gate. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage for the Neovim writer → `strudel-mcp` boundary. It is
**not** part of `tests/run.sh`, `make check`, `make verify` or CI. The
deterministic structure checks live in `tests/helper/mcp-manual.test.mjs`.

## 1. Purpose

Deterministic specs prove the writer's schema, permissions, throttling and
cleanup, and Rust specs prove the server's snapshot validation. Only a person
can confirm that a live Neovim session actually feeds `strudel://session/buffer`
to an MCP client, that stale snapshots produce informative errors, and that
editing remains responsive while context is shared.

The wizard does not install, download or build anything. The operator supplies
a locally built `strudel-mcp` binary in `STRDL_MCP_CONTEXT_SERVER`.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 1 | deterministic writer specs |
| T2 | default-off config | 1 | inert setup writes no snapshot |
| T3 | live snapshot | 1 | writer → `strudel://session/buffer` |
| T4 | explicit failure | 1 | stale snapshot produces a clear error |
| STRESS | live editing | 1 | repeated reads while editing |

Total: **5 cases**, complexity 1–5. Do not skip ahead; an early failure makes
later results hard to interpret. Every case's steps and repeatable commands are
embedded as comments in its generated `.strudel` buffer, so instructions
survive Neovim's alternate screen. Case details print before and after launch.

## 3. Prerequisites (explicit, one-time)

1. A locally built `strudel-mcp` binary from the sibling project, supporting
   `STRUDEL_MCP_CONTEXT_FILE` and `strudel://session/*`.
2. `STRDL_MCP_CONTEXT_SERVER` set to that executable path. An unset path makes
   `scripts/mcp-context-query.mjs` fail with an explicit JSON error; record
   `skip`, not `fail`.
3. Neovim 0.11+ and `strdl.nvim` on `runtimepath`, as provided by
   `scripts/dev-session.sh`. No audio runtime, network or browser is needed.

## 4. Procedure

From the repository root:

```sh
STRDL_MCP_CONTEXT_SERVER=/abs/path/to/strudel-mcp make mcp-context-manual
```

`STRDL_MCP_CONTEXT_FILE` is exported to each generated case session. For C003
and C005, keep the Neovim dev session open while running the shell query —
`VimLeavePre` removes the snapshot on exit by design. For C004, the stale
snapshot path stays in the temp directory until the shell query completes.

Useful flags:

```sh
node scripts/mcp-context-manual.mjs --list
node scripts/mcp-context-manual.mjs --only C003 --run
node scripts/mcp-context-manual.mjs --tier T4 --run
node scripts/mcp-context-manual.mjs --resume --run
node scripts/mcp-context-manual.mjs --no-launch --run
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures ask for a short reason; `skip` is for environment limits such as a
missing server binary. Quitting early keeps recorded verdicts.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/mcp-context-manual/results/` (gitignored). Records carry
`version: "strdl/mcp-context-manual/1"`, ISO `at`, `case_id`, `status`, and
optional `note` / `title` / `tier`. Use `--results <path>` for a specific log
and `--resume` to continue from all earlier logs. The deterministic test never
reads human verdicts as a pass condition.

## 6. Triage

- `fail`: reproduce with `--only`, then add a deterministic regression where
  possible. A raw Lua exception, a modal prompt, a mutated buffer or a frozen
  editor is always a real failure.
- `skip`: state the exact environment limitation (for example a missing local
  `strudel-mcp` binary). A structured MCP error naming `stale` in C004 is the
  expected pass condition, not a skip.
- Environment skips are separated from real failures when the agent reads the
  log.

After a human run, the agent reads the JSONL log and states plainly which
checks a person executed and which were not.
