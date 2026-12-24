# Hidden Chromium launch policy walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns tiers, prerequisites, response protocol, result contract and
triage. It is **not** a required gate: `tests/run.sh`, `make check`,
`make verify` and CI never run it. Deterministic structure checks live in
`tests/helper/browser-policy-wizard.test.mjs`; policy enforcement is gated by
`tests/helper/browser-policy.test.mjs` and `tests/unit/config_spec.lua`.

## Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic gate, hidden launch with no window or CDP port |
| T2 | policy rejection | 3 | rejected CDP flag, external URL and nonzero inert `cdp_port` |
| T3 | operator overrides | 1 | `CHROMIUM_PATH` and benign launch args under the policy |
| STRESS | stress | 1 | repeated `:StrdlGo`/`:StrdlStop` with no leaked ports or processes |

Total: **7 cases**, complexity 1–7. Tiers escalate in order; do not skip ahead.

## Prerequisites (explicit, one-time)

1. Run `:StrdlBootstrap` once and make a local Chromium available; clear any
   `:checkhealth strdl` WARN before starting.
2. `ss` (or `lsof`) is useful for checking that no Chromium debugging port is
   listening; absence of the tool is an environment `skip`, not a regression.

## Procedure

From the repository root:

```sh
make browser-policy-wizard
```

or directly:

```sh
node scripts/browser-policy-wizard.mjs --run
```

Useful flags:

```sh
node scripts/browser-policy-wizard.mjs --list
make browser-policy-wizard ARGS='--only BP003 --resume'
node scripts/browser-policy-wizard.mjs --tier T2 --run
```

`--run` requires a TTY. `--no-launch` repeats case details without launching
Neovim. Through Make, pass wizard flags in `ARGS='...'`; a trailing flag after
the target is parsed by `make` itself and never reaches the wizard.

BP001 and BP003–BP005 run shell commands with inherited output; BP002, BP006
and BP007 open an isolated dev session on the generated `.strudel` fixture with
`STRDL_SESSION_FILE` and `STRDL_ROOT`. Case details print before and after each
launch because Neovim's alternate screen can erase the first print.

## Response protocol

At each case: `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures and skips ask for a short reason; `q` stops early and keeps results
already recorded.

## Result contract

Verdicts append one JSON line per case under
`tests/fixtures/browser-policy-wizard/results/<timestamp>.jsonl` (or
`--results`):

```json
{"version":"strdl/browser-policy-wizard/1","at":"2026-12-23T00:00:00.000Z","case_id":"BP003-reject-cdp-flag","status":"pass"}
```

`--resume` reads the latest log (or `--results`) and skips ids with
`status: "pass"`. Logs are local operator evidence and never gate CI.

## Triage

| Observation | Likely cause | Action |
| --- | --- | --- |
| Chromium debugging port is listening | helper launched with a forbidden flag | `fail` with exact config and `ss -ltnp` output (ADR-0071) |
| External `url` load succeeds | config validation bypassed | `fail` with config source; check `setup()` errors |
| Safe `CHROMIUM_PATH` fails to launch | invalid executable or missing WebGL | `skip` for environment; `fail` if policy rejected a benign flag |
| Stray Chromium after `:StrdlQuit` | cleanup regression | `fail` with exact start/stop sequence |
