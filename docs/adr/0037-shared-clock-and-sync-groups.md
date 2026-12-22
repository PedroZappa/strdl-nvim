# ADR-0037: Opt-in shared clock and sync groups

- **Status:** Design record only (Accepted 2026-12-08); shared clock and sync
  groups confirmed as a non-goal by operator decision on 2026-12-22 (R-122).
  The unwired `lua/strdl/sync.lua` prototype and its spec were retired; no
  `strdl/1` protocol fields were added.
- **Date:** 2026-12-08
- **Context:** WP13 introduced named sessions with isolated transport, eval
  targets, and visual windows. R-51 corrected the inline time base to use
  scheduler time (`time`, `phase`). R-60 was approved by the user on 2026-12-08,
  superseding the earlier deferral R-26 without rewriting that record. There is
  currently no way for patterns in different buffers or sessions to share one
  phase, so aligned live sets are impossible.
- **Problem:** each session owns its own scheduler and helper browser. A naive
  global wall clock would drift from audible playback; a single forced session
  would break the isolation guarantees of WP13 and ADR-0014.
- **Decision (design):**
  1. Introduce an **opt-in sync group**: a named, bounded set of existing
     sessions. A group has one **coordinator** session and up to eight
     **followers**. No session joins a group implicitly.
  2. The coordinator's runtime events supply the shared clock. Additive
     `strdl/1` fields on `pattern_events` / `status`: `sync_group` (string),
     `sync_role` (`coordinator`|`follower`), and `clock` with `{ epoch, time,
     phase, seq, owner }`. Older clients ignore them; no protocol-version bump.
  3. Followers convert the coordinator clock into a local offset:
     `local_time = coordinator.time + offset`, where `offset` is captured on
     join and corrected only by a bounded drift step (to avoid phase jumps).
     Evaluation and consent remain per session; the group never starts audio.
  4. Public API: `strdl.sync.create(name)`, `join(session, name)`,
     `leave(session)`, `status()`, and `shutdown()`. No default keymap and no
     new user command until real use justifies one.
  5. Failure handling is explicit: coordinator exit, protocol mismatch, or
     over-bound drift disables the group with a structured `StrdlLog` entry and
     returns followers to their own clocks. `VimLeavePre` destroys all groups.
  6. Runtime visualization and the R-51 clock consume the group clock when a
     session is a follower; without a group they keep local time.
- **Alternatives considered:** host wall clock (drifts from audio), forcing one
  global session (breaks WP13 isolation), external clock service (new dependency
  and network surface), reusing the runtime helper's loopback channel for cross
  browser sync (would couple invisible browser instances).
- **Consequences:** a new internal `lua/strdl/sync.lua` module and additive
  protocol fields are needed. Required CI stays deterministic with fakes; no
  real browser or network is used. Group membership is bounded and auditable.
  Visual alignment becomes possible but only with an explicit coordinator.
- **Exit criteria for R-60 implementation:** this ADR accepted; fake-based
  tests for create/join/leave, coordinator exit, drift correction, and
  `VimLeavePre`; no cross-session coupling when sync is disabled; helper tests
  for additive fields and unknown-field tolerance; opt-in real check recorded,
  never a required gate.
- **Related decisions:** ADR-0013, ADR-0014, ADR-0026, ADR-0032, ADR-0035,
  roadmap R-26 (deferred, now superseded by this approved work) and R-60.
