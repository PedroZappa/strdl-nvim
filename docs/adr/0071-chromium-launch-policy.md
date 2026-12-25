# ADR-0071: Hidden Chromium launch and URL policy

- **Status:** Accepted
- **Date:** 2026-12-23
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0024](0024-v1-api-stability.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md),
  [ROADMAP R-126](../ROADMAP.md)

## Context

`runtime-helper/browser.mjs` forwards operator `launch_args`, `url` and
`chromium` verbatim to Playwright. A `--remote-debugging-port` flag opens an
unauthenticated local CDP TCP listener that can control the page and its
`window.strudelMirror` bridge; an external `url` loads third-party content into
a page with `__strdlEmitLog` / `__strdlEmitInlineImage` bindings attached.
`runtime.engine.cdp_port` was inert, implying control that does not exist.
Project `.strdl/config.json` already cannot set these keys, so the exposure is
operator-config-only (default posture is safe), but it should not be possible to
misconfigure it silently.

## Decision

- Enforce the launch policy in two independent layers: `lua/strdl/config.lua`
  validation and `runtime-helper/browser-policy.mjs` called by `createBrowser`
  before launching (fail-loud `browser_policy_violation`, non-retryable).
- Reject `--remote-debugging-*` flags, `--remote-allow-origins`, `--no-sandbox`,
  `--disable-web-security`, `--disable-site-isolation-trials`,
  `--user-data-dir`, and `--headless` / `--headless=new` / `--headless=old`.
  Both `--flag` and
  `--flag=value` forms are checked. Other flags remain allowed.
- Restrict operator `runtime.engine.url` (and `createBrowser({ url })`) to
  `http://127.0.0.1...` or `http://localhost...` with no credentials and a
  valid port; the bundled local loopback page remains the default. An
  operator-supplied loopback URL is trusted, including any redirect target it
  serves.
- Keep `runtime.engine.cdp_port = 0` as a reserved inert key under
  `config_version = 1` (ADR-0024 deprecation policy) and reject any nonzero
  value with a message naming ADR-0008 and R-126. No CDP TCP listener is opened.
- `CHROMIUM_PATH` and `runtime.engine.chromium` remain operator-trusted
  executable overrides, explicitly named in `USER_MANUAL.md` §11.

## Consequences

- A misconfigured operator setup fails at `setup()` or `connect()` with an
  actionable error instead of exposing CDP or attaching the bridge to a remote
  page.
- Operators can still pass benign Chromium flags and point at a local loopback
  page; no dependency or stable config key is removed in `v1.8.0`.
- `tests/helper/browser-policy.test.mjs` and `tests/unit/config_spec.lua` gate
  both layers deterministically without launching Chromium.

## Alternatives considered

- **Allowlist every Chromium flag:** rejected as brittle across Chromium
  releases; deny-list targets the specific boundary crossings.
- **Remove `cdp_port` immediately:** rejected under ADR-0024 (stable keys are
  deprecated for at least one minor with a warning before removal).
- **Wire `cdp_port` to a loopback TCP listener:** rejected; the helper uses
  Playwright's pipe transport (ADR-0008) and needs no TCP debugging port.
