# ADR-0035: Bounded upstream geometry feed for inline visuals

- **Status:** Accepted (2026-12-08) — bounded upstream geometry feed, no new
  dependency.
- **Date:** 2026-12-08
- **Decision needed:** whether to emit compact geometry from the pinned Strudel
  painters instead of duplicating their formulas in Lua.

## Context

`docs/archive/plans/INLINE_LOOK_PARITY_PLAN.md` records the pinned REPL's visual
contract from
the vendored `@strudel/repl@1.3.0`, `@strudel/draw@1.2.6`, and
`@strudel/web@1.3.0` bundles. R-55 implemented a faithful native grid by
re-stating the pianoroll formulas in `lua/strdl/visual/animation.lua`. R-57/R-58
(pitchwheel, spiral, scope, spectrum) would require several more such
re-statements, which will drift from the pinned packages.

The pinned draw package exports `__pianoroll`, `pitchwheel`,
`getPunchcardPainter`, `getDrawOptions`, and theme helpers
(`runtime-helper/public/vendor/@strudel/draw/dist/index.mjs:615-643`); spiral
and punchcard painters are reachable through
`queryArc(0, 0, { painters })` (`draw/dist/index.mjs:44-49, 559-560`). The web
package exports `drawTimeScope`, `drawFrequencyScope`, and analyser helpers
(`web/dist/index.mjs:9915-9924`). Painters use only ordinary 2D canvas
primitives (`fillRect`, `strokeRect`, `fillText`, `arc`, `moveTo` /`lineTo`,
`stroke` /`fill`, `globalAlpha`).

**[Inference, not executed]** a fake 2D context in the hidden page can call
these painters and emit compact shapes instead of pixels. All three packages
are already vendored and AGPL-3.0-or-later, compatible with this AGPLv3
project; attribution must be preserved. No new dependency is proposed.

Inline virtual lines cannot host PNG frames, and the helper's existing
`captureFrame()` path serialises whole canvases and cannot reliably select a
specific widget canvas (`runtime-helper/public/index.html:36-77`).

## Decision

Add one **additive** `strdl/1` event, `visual_geometry`, emitted by the hidden
page and normalised by the helper:

```
{ version = 'strdl/1', event = 'visual_geometry',
  params = { stream_id, source = 'native', view, seq, time, phase,
             widget_id, widget_type, shapes = { ... } } }
```

Each shape is a bounded primitive: `kind` (`rect`, `line`, `arc`, `poly`,
`text`), coordinates/size, colour, alpha, stroke/fill flags, font size, and
text. Caps: at most 512 shapes per batch, bounded string length and numeric
range. No base64, no PNG, no composition code beyond hap-derived labels, no
telemetry, and no new protocol version — older clients ignore unknown events.

Implementation constraints:

- The fake context lives only inside the hidden page; it never creates a
  visible canvas or DOM node and never calls `getImageData` on real pixels.
- Helper validation rejects out-of-bounds shapes; Lua validation preserves
  them; the renderer maps shapes to extmark chunks with the existing
  `accessibility.highlight` / `glyph` gates.
- The current local renderer remains the fallback when geometry is absent, so
  older helpers, disabled streams, and deterministic fakes still work.
- Licensing: preserve the vendored packages' notices; reuse is algorithmic
  invocation of already-declared dependencies, not copying source into Lua.
- Measure before optimising (ADR-0028): record shape/byte counts and
  helper-to-extmark latency before setting any budget; do not change fps.

## Alternatives considered

- **Duplicate formulas locally in Lua:** no protocol change, but R-57/R-58
  would add several more approximations with known drift risk.
- **PNG capture of widget canvases:** rejected because inline virtual lines
  cannot host pixels and widget canvases are not tagged for selection.
- **Reuse CodeMirror/DOM widget machinery:** rejected because Neovim is the
  editor; no browser UI is exposed.
- **Bump the `strdl/1` version:** rejected; additive unknown-event tolerance
  is sufficient.

## Consequences

- A new protocol event type and helper/client routing must be documented in
  `docs/PLUGIN_SKELETON.md` and tested with fakes.
- Look parity follows pinned upstream formulas instead of our re-statements.
- The fake-context reuse is an inference from source, so the first
  implementation must include golden shape tests against the six fixtures and
  an opt-in real hidden-engine check before any parity claim.
- No new dependency, no visible browser, no image backend, and no pixel data
  enter the editor.

## Acceptance criteria (R-56)

- ADR accepted before code.
- Helper unit tests cover shape caps, bounds, and unknown-event tolerance.
- Lua tests preserve and reject malformed shapes; older events remain valid.
- Golden shape tests for `tests/fixtures/inline/*.strudel`; deterministic gates
  unchanged; opt-in real check recorded but not required in CI.
- `NO_COLOR=1 make check` green and attribution/licensing notes preserved.

## Related decisions

- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` envelopes.
- [ADR-0026](0026-privacy-and-security-boundaries.md) — privacy boundaries.
- [ADR-0028](0028-visual-performance-and-export-decisions.md) — advisory
  budgets.
- [ADR-0033](0033-inline-visual-parity-contract.md) — native-text baseline.
- [ADR-0034](0034-scope-and-spectrum-inline-feasibility.md) — analyser feed.
- [`../INLINE_LOOK_PARITY_PLAN.md`](../archive/plans/INLINE_LOOK_PARITY_PLAN.md)
  — Stage 2.
