# Documentation index — `strdl.nvim`

Read in this order. Ownership of every document is defined once in
[`../AGENTS.md`](../AGENTS.md#2-sources-of-truth).

## Start here (current)

| Document | Purpose |
| --- | --- |
| [`README.md`](../README.md) | Install, quick start, troubleshooting |
| [`USER_MANUAL.md`](USER_MANUAL.md) | Guided workflow, config, commands, troubleshooting |
| [`../doc/strdl.txt`](../doc/strdl.txt) | In-editor Vim help and API reference |
| [`COMMANDS.md`](COMMANDS.md) | Compact command index |
| [`../SPEC.md`](../SPEC.md) | Product and technical specification |
| [`ROADMAP.md`](ROADMAP.md) | Open and deferred work |
| [`RELEASE.md`](RELEASE.md) | Current release status, pins, compatibility, upgrades |
| [`VERSIONING.md`](VERSIONING.md) | Semver policy and `dev` / `main` branch flow |
| [`DEVELOPMENT.md`](DEVELOPMENT.md) | Contributor workflow, gating, opt-in checks |
| [`LOCAL_DEVELOPMENT.md`](LOCAL_DEVELOPMENT.md) | Portable source-checkout setup |
| [`../CHANGELOG.md`](../CHANGELOG.md) | User-visible changes |

## Contracts

| Document | Purpose |
| --- | --- |
| [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) | Config schema, API/command surface, protocol and visual/session contracts |
| [`DOCUMENTATION_STYLE.md`](DOCUMENTATION_STYLE.md) | In-code doc-comment dialect, tags and coverage rules |
| [`adr/README.md`](adr/README.md) | Accepted architectural decisions |

## Verification records

- [`TEST_PLAN.md`](TEST_PLAN.md) — short current-gate header followed by dated
  chronological evidence.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) — historical WP0–WP13
  acceptance record; **do not use for current pins**.

## Opt-in operator procedures

These are catalog-driven interactive checks in
[`../scripts/menu.mjs`](../scripts/menu.mjs) (`make wizard` /
`make real-check`); they are never part of `make verify` or CI.

`CHORD_AUDIO_PARITY_MANUAL.md`, `COMPLETION_MANUAL.md`,
`FULL_WINDOW_MANUAL.md`,
`EXTERNAL_IO_MANUAL.md`,
`EXTMARKS_MANUAL.md`, `HYDRA_VISUAL_MANUAL.md`, `LABEL_EVAL_MANUAL.md`,
`MCP_MANUAL.md`, `MULTI_CALL_MANUAL.md`, `PIANOROLL_PARITY_MANUAL.md`,
`SLIDER_MANUAL.md`, `BROWSER_POLICY_MANUAL.md`,
`PITCHWHEEL_PARITY_MANUAL.md`, `PUNCHCARD_PARITY_MANUAL.md`,
`SCAFFOLD_MANUAL.md`, `SCOPE_PARITY_MANUAL.md`, `SOURCE_HIGHLIGHT_MANUAL.md`,
`SPECTRUM_PARITY_MANUAL.md`, `SPECTRUM_WATERFALL_MANUAL.md`,
`SPIRAL_PARITY_MANUAL.md`,
`VISUAL_MATRIX.md`.

## Historical records

These record completed work and superseded decisions. **Do not use for current
pins or active ownership**; use `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

- 17 historical implementation plans, capability studies and pin studies live
  in [`archive/plans/`](archive/plans/).
- Dated roadmap archives live in [`archive/`](archive/).
- Accepted architectural decisions live in [`adr/`](adr/).
