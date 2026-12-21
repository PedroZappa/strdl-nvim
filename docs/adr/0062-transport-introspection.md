# ADR-0062: Read-only transport and clock introspection

- **Status:** Accepted (2026-12-21). Authorizes the R-112 additive read-only
  API.
- **Date:** 2026-12-21
- **Relates to:** [ADR-0013](0013-versioned-helper-protocol.md),
  [ADR-0024](0024-v1-api-stability.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md),
  [`PLUGIN_SKELETON.md`](../PLUGIN_SKELETON.md) §5,
  [`ROADMAP.md`](../ROADMAP.md) R-112.

## Context

The offline reference documents `getClockTime`, `getCps`, `getIsStarted` and
`getPattern`, but Neovim only exposes `:StrdlTempo`, `:StrdlInfo` and
`:StrdlPerf`. Status lines and scripts cannot read current clock/pattern state
without changing playback. The hidden helper already has a `status` control
method; adding a separate protocol method would be unnecessary surface.

## Decision

- Extend the existing `strdl/1` `status` result with an additive `clock` object:
  `cps` (finite > 0 or null), `time` (finite >= 0 or null), `started`
  (boolean or null) and `pattern` (boolean or null). No protocol version bump
  is required; older clients ignore the field.
- Expose `strdl.transport_info(callback)` for an asynchronous read through the
  existing `status` control method, and `strdl.transport()` for the cached
  synchronous snapshot used by status lines. The snapshot carries
  `version = 'strdl/transport-info/1'`, `state`, `session` and the four clock
  fields. Unavailable values are nil in Lua and null in `strdl/1`.
- No playback control, consent grant, evaluation change, config key, network
  access or new control command is introduced. No data leaves the machine; all
  fields are numeric or boolean metadata.
- Values are bounded by the helper's normalizer and again in Lua. A missing
  engine or malformed payload yields all-unavailable fields rather than zero,
  false or a raised error.

### ADR-0024 classification

- The two new canonical functions are stable additive API: their schema,
  bounds, unavailable-state values and read-only behavior are contractual.
- The hidden page's source of individual fields is experimental and may change
  with a changelog note, provided the normalized contract is preserved.
- Existing `:StrdlTempo`, `:StrdlInfo` and `:StrdlPerf` behavior is unchanged;
  no major version or migration is required.

## Rationale

Reusing `status` avoids a new protocol method and keeps the read local and
auditable. The async/sync pair supports both script callbacks and statusline
polling without blocking Neovim on helper I/O.

## Alternatives

- **New `clock` protocol method** — rejected: duplicates existing status
  transport and adds a versioned contract for read-only metadata.
- **Expose raw page fields directly** — rejected: unavailable values must not
  be confused with zero or false, and unbounded values can mislead scripts.
- **Add a `:StrdlTransport` command** — rejected: R-112 forbids a new control
  command; the canonical Lua API is sufficient for scripts and status lines.

## Consequences

- `PLUGIN_SKELETON.md`, `USER_MANUAL.md`, `doc/strdl.txt`, helper specs and
  Lua specs must describe the additive field and API.
- The cached sync accessor is only as fresh as the last async read; callers
  that need current values must call `strdl.transport_info()`.
