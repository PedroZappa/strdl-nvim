# MCP muted runtime manual

**Status:** opt-in, human-executed procedure; not implemented as a gate. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage for the Neovim grant → dedicated muted Chromium listener →
`strudel-mcp` boundary. It is **not** part of `tests/run.sh`, `make check`,
`make verify` or CI. Deterministic structure checks live in
`tests/helper/mcp-runtime-manual.test.mjs`.

## 1. Purpose

Deterministic specs prove the grant lifecycle, listener caps, prefilter and
NDJSON contract. Only a person can confirm that `:StrdlGrantMcpEval` starts the
dedicated muted helper, that `strudel_pattern_events` returns real events with
no audible output, that blocked sources produce explicit errors, and that
revocation stops the helper without disturbing editing.

The wizard does not install, download or build anything. The operator supplies
a locally built `strudel-mcp` binary in `STRDL_MCP_CONTEXT_SERVER` and a
literal `127.0.0.1:<port>` in `STRUDEL_MCP_RUNTIME_ENDPOINT`. The Playwright
bundled Chromium must already be installed for real browser evaluation
(`runtime-helper/node_modules/.bin/playwright-core install chromium`, an
explicit opt-in install).

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 1 | deterministic grant and listener specs |
| T2 | default-off config | 1 | inert setup and explicit unavailable error |
| T3 | muted evaluation | 1 | granted real events with `audible: false` |
| T4 | explicit failure | 1 | network prefilter and playback refusal |
| STRESS | revocation | 1 | helper teardown while editing |

Total: **5 cases**, complexity 1–5. Do not skip ahead; an early failure makes
later results hard to interpret. Every case's steps and repeatable commands are
embedded as comments in its generated `.strudel` buffer. Case details print
before and after each launch.

## 3. Prerequisites (explicit, one-time)

1. A locally built `strudel-mcp` binary supporting
   `STRUDEL_MCP_RUNTIME_ENDPOINT` and `strudel_pattern_events`. The query
   helper defaults to a sibling `strudel-mcp/target/debug/strudel-mcp`
   checkout; set `STRDL_MCP_CONTEXT_SERVER` for any other location (no
   machine-specific path is assumed).
2. `STRDL_MCP_CONTEXT_SERVER` set to that executable and
   `STRUDEL_MCP_RUNTIME_ENDPOINT` set to a literal `127.0.0.1:<port>`.
   Both the wizard and `scripts/mcp-runtime-query.mjs` default to
   `127.0.0.1:43995` when the variable is unset.
3. Neovim 0.11+ with `strdl.nvim` on `runtimepath` and Playwright bundled
   Chromium installed. No audio device, network or visible window is needed.

## 4. Procedure

From the repository root:

```sh
STRDL_MCP_CONTEXT_SERVER=/abs/path/to/strudel-mcp \
STRUDEL_MCP_RUNTIME_ENDPOINT=127.0.0.1:43995 \
  make mcp-runtime-manual
```

Useful flags:

```sh
node scripts/mcp-runtime-manual.mjs --list
node scripts/mcp-runtime-manual.mjs --only R003 --run
node scripts/mcp-runtime-manual.mjs --tier T4 --run
node scripts/mcp-runtime-manual.mjs --resume --run
node scripts/mcp-runtime-manual.mjs --no-launch --run
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures ask for a short reason; `skip` is for environment limits such as a
missing binary or Chromium install. Quitting early keeps recorded verdicts.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/mcp-runtime-manual/results/` (gitignored). Records carry
`version: "strdl/mcp-runtime-manual/1"`, ISO `at`, `case_id`, `status`, and
optional `note` / `title` / `tier`. Use `--results <path>` for a specific log.
The deterministic test never reads human verdicts as a pass condition.

## 6. Triage

- `fail`: reproduce with `--only`, then add a deterministic regression where
  possible. Audible output, a CDP listener, a leaked token, a frozen editor or
  a silent empty result on a blocked source is always a real failure.
- `skip`: state the exact environment limitation (missing local server binary
  or Playwright Chromium). A structured `network_samples_blocked` or
  `sandbox_failure` in R004 is the expected pass condition, not a skip.
- Environment skips are separated from real failures when the agent reads the
  log.

After a human run, the agent reads the JSONL log and states plainly which
checks a person executed and which were not.
