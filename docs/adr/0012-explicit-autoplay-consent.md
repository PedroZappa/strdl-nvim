# ADR-0012: Explicit per-session autoplay consent

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The hidden engine removes the visible browser, but Chromium's autoplay policy
still requires a user gesture before Web Audio can start. Earlier planning used
an ambiguous `runtime.engine.autoplay_gesture = true` default, which would
allow a simulated gesture without a clear performer action. That risks
bypassing a browser policy and surprising a user during a set.

## Decision

- `runtime.engine.autoplay_gesture` defaults to `false`.
  - `false` means never simulate a gesture.
  - `'prompt'` means ask for consent on the first audio start of a session.
- `:StrdlEnableAudio` / `strdl.grant_autoplay()` grant consent for the current
  session only. No persistent grant is planned by default.
- The helper enforces the gate independently of the Neovim client.
  Gesture-dependent operations are planned to fail with
  `AUTOPLAY_CONSENT_REQUIRED` until the session is granted.
- Health output reports one of `not granted`, `prompt configured`, or
  `granted`.
- The hidden page holds one explicit `AudioContext` in `suspended` state from
  startup (avoiding an upstream `@strudel/web@1.4.0` self-close of its shared
  context). Only the helper's `consent { autoplay: true }` control calls
  `initAudio`, which resumes that context; `strudelMirror.audioState()` exposes
  the state for opt-in real checks.

This supersedes the ambiguous default in earlier documentation; the retained
"ask before simulating a gesture" lesson of
[ADR-0004](0004-browser-cdp-runtime-bridge.md)
and [ADR-0008](0008-hidden-headless-engine.md) is made explicit.

## Consequences

- No gesture is simulated by default, so audio requires a deliberate action.
- Grants must be tracked per session and are dropped when the session ends.
- The helper cannot trust a client-side flag alone; tests need a fake helper
  that rejects ungranted requests.
- Consent denials are planned as structured `StrdlLog` entries with
  `data.kind = 'consent_denied'`, not as new user autocommands.

## Alternatives considered

- Keep the `true` default: rejected as ambiguous and policy-bypassing.
- Persist a global grant: rejected because consent should not outlive a
  session by default.
- Never allow a simulated gesture: rejected because it would block audio in
  the hidden engine.

## Related decisions

- [ADR-0008](0008-hidden-headless-engine.md) — hidden engine context.
- [ADR-0013](0013-versioned-helper-protocol.md) — versioned consent failure
  code.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — session-scoped grant.

## Amendment (2026-12-09): visuals do not require audio consent

A manual `:StrdlEval` with `runtime.eval.autostart = true` previously failed
outright when no consent had been granted, so pattern events, animated inline
text, and `@strudel/draw` canvas frames never appeared. The Lua eval layer now
downgrades such a request to `autostart = false` with a non-modal notice and a
structured `autostart_downgraded` log when the session has no grant. Audio still
requires an explicit per-session grant; the helper gate is unchanged. This keeps
visual feedback available during a set without weakening audio consent.
