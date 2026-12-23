# ADR-0026: Privacy and security boundaries for `v1.0.0`

- **Status:** Accepted; network wording reconciled with ADR-0031 on
  2026-12-23 (R-128).
- **Date:** 2026-12-03
- **Relates to:** [ADR-0006](0006-optional-node-helper.md),
  [ADR-0012](0012-explicit-autoplay-consent.md),
  [ADR-0019](0019-capture-export-and-external-io.md),
  [ADR-0023](0023-opt-in-tooling-bootstrap.md)

## Context

The plugin already claims no telemetry and local-only behavior. For `v1.0.0`
the network, filesystem, process, and consent surfaces need one auditable
statement. The plugin owns a Node helper, a hidden Chromium, optional npm
installs, local exports, workspace trust, and evaluation of buffer text.

## Decision

- **Network:** the only outbound registry access is the explicit, confirmed
  bootstrap (`npm install` for the pinned LSP, `npm pack` for the pinned parser,
  and `npm ci --ignore-scripts --prefix runtime-helper` for optional helper
  dependencies when the plugin directory is writable; ADR-0023/0056 amendments)
  and, when `runtime.network.sample_maps = true` (default), the seven
  `raw.githubusercontent.com` sample-map URLs accepted by
  [ADR-0031](0031-network-sample-maps.md) and announced via a non-modal
  `sample_maps_network` log entry. The runtime helper serves its bundled page
  on `127.0.0.1` only and uses a local import map; there is no CDN fetch,
  remote evaluation, or plugin telemetry, and composition text never leaves the
  machine. External OSC/WebMIDI targets are default-off and require explicit
  configuration.
- **Filesystem:** exports are confined to the configured export directory with
  path containment checks. Snippet and sample roots outside trusted directories
  require explicit per-session acceptance, and symlink escapes are rejected.
  Parser and LSP artifacts are written only under `stdpath('data')/strdl`;
  confirmed helper dependencies may also write
  `<plugin>/runtime-helper/node_modules`.
  No project config file is executed as code.
- **Consent:** `runtime.engine.autoplay_gesture = false` never simulates a
  gesture; `'prompt'` asks on first audio start. `:StrdlEnableAudio` /
  `strdl.grant_autoplay()` grants per session, and the helper enforces consent
  independently. The hidden page keeps one `AudioContext` suspended until the
  helper's consent control resumes it. Health reports the state in all cases.
- **Processes:** helper and Chromium are owned by the plugin, quit and
  `VimLeavePre` reap them, and `disconnect` never kills a user-attached helper.
- **Commands:** bootstrap and parser installation pass argument arrays to
  `vim.system`; no user-controlled string is interpreted by a shell. Exact pins
  come from validated config, not from free-form input.
- **Logging:** default logs redact composition text and binary frames;
  `debug.include_code = true` is an explicit opt-in with a warning.

## Consequences

- Any new network call, filesystem write outside the documented roots, or
  shell-string command requires a new ADR and a deterministic test before it
  ships.
- Required gates never invoke npm, a browser, a network service, or external
  devices; opt-in checks remain outside CI.
- Users can rely on the same privacy statement for `v1.0.0` as for `v0.1.0`,
  with the added, explicitly disclosed bootstrap network step.

## Validation status for `v1.0.0`

- **External I/O (R-12):** deterministic `tests/io/*` and
  `tests/helper/io.test.mjs` cover RIFF/WAVE bytes, export path containment,
  default-off OSC/WebMIDI, explicit enablement, and audio reinitialization. Real
  device and real WAV rendering checks remain opt-in and are not a required
  gate; `v1.0.0` closes this item on fake evidence plus that documented
  boundary.
- **Process cleanup (R-13):** `tests/unit/runtime_spec.lua` and
  `tests/unit/visual_spec.lua` assert per-session `quit` / `VimLeavePre` cleanup
  with fakes, and the opt-in `real_headless_engine.sh` smoke verifies owned
  process teardown. A real multi-session process audit is not recorded.
- **Consent UX (R-14):** `tests/unit/runtime_spec.lua` and `tests/helper/` cover
  `false`, `'prompt'`, grant, and decline with independent helper enforcement.
  The opt-in real smoke verifies no audio starts without a grant; real
  interactive prompt rendering is not automated.

## Alternatives considered

- **Shell-string commands for bootstrap:** rejected; argument arrays avoid
  injection and quoting ambiguity.
- **Global npm install or automatic setup install:** rejected; both widen the
  security and permission surface (ADR-0023).
- **Unrestricted project config execution:** rejected; `.strdl/config.json`
  stays data-only.
