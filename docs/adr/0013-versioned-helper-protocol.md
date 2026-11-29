# ADR-0013: Versioned helper protocol and config migration

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The Node helper owns a browser process, bundled packages, and a JSON-lines
control protocol. Without versioning, a plugin/helper mismatch could silently
change evaluation semantics, frame shapes, or consent behavior. Project config
files also need an explicit migration path that never executes project-supplied
code.

## Decision

- Root configuration carries `config_version = 1`.
- Every helper protocol envelope carries `version = 'strdl/1'`.
- The helper handshake reports `helper_version`, `protocol_version`, bundled
  `@strudel` package versions, Chromium version, and `capabilities`.
- Stability tiers are planned: core control (connect, evaluate, stop, logs,
  errors), stable optional features (visuals, pattern events), and
  experimental features (capture/export, OSC/MIDI).
- Config migration is explicit and data-only. Unknown or newer versions fail
  closed with a structured log entry; user files are never silently rewritten.
- Semver policy: patch releases do not change the envelope; minor releases may
  add optional fields or capabilities; a major change bumps the protocol
  version string and requires a new ADR.

## Consequences

- Health output and `strdl.health_report()` can explain version skew before an
  eval attempt.
- Tests can pin exact envelope, handshake, and config shapes.
- Experimental capabilities must not become implicit dependencies of core
  editing or evaluation.
- Supporting multiple protocol versions is deferred until a concrete need is
  documented.

## Alternatives considered

- Unversioned JSON-lines: rejected because silent drift would be undetectable.
- Negotiate arbitrary versions on every connection: deferred as unnecessary
  for the pinned first release.
- Silent auto-migration of project config: rejected as unsafe and surprising.

## Related decisions

- [ADR-0006](0006-optional-node-helper.md) — helper remains optional.
- [ADR-0007](0007-published-lsp-v1-contract.md) — separate LSP version pin.
- [ADR-0012](0012-explicit-autoplay-consent.md) — consent failure codes.
- [ADR-0019](0019-capture-export-and-external-io.md) — experimental tier.
