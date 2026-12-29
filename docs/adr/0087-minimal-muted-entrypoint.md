# ADR-0087: Minimal muted evaluation entrypoint (draft)

- **Status:** Proposed (2026-12-29 draft; **operator accept/decline pending**).
  No implementation is authorized by this document.
- **Date:** 2026-12-29
- **Relates to:** [ADR-0083](0083-opt-in-muted-runtime-evaluation-endpoint.md)
  (opt-in muted runtime evaluation endpoint), R-143,
  `strudel-mcp/docs/development/RUNTIME_A1_THREAT_MODEL.md` (signed residual
  risk acceptance, 2026-12-28).

## Context

The ADR-0083 muted Chromium listener currently loads the operator's Strudel
REPL page with `--mute-audio`, `autostart: false`, CSP, stripped audio globals,
`--no-proxy-server`, host-resolver rules, WebRTC UDP policy, and browser-level
route/WebSocket egress denial. It never shares the operator's REPL page or
audio consent.

ADR-0083 records as an accepted residual risk that this page still carries the
full editor UI, CodeMirror, visual/Hydra canvas paths, audio worklet bindings
and DOM surface, and that the Strudel REPL compiles the request's `source` as
arbitrary JavaScript. Containment therefore rests on Chromium isolation,
egress denial and process kill, not on a mini-notation-only input grammar.
R-143 asks whether a dedicated minimal HTML entrypoint would materially reduce
that attack surface.

## Options

1. **Keep the hardened operator page (status quo).** The A1 residual risk is
   already signed by the operator; no new helper asset or bundle is needed.
   The muted page retains editor and visual/audio code paths that the request
   cannot legitimately use.
2. **Minimal muted entrypoint for ADR-0083 only.** Serve a dedicated HTML page
   over the same loopback endpoint that loads only the pinned Strudel evaluation
   modules (transpiler, pattern/mini, minimal `@strudel/web` eval scope) needed
   to compile `source` and emit bounded `visual_image`/event output. Omit
   CodeMirror, editor keybindings, visual/Hydra canvas pipelines, audio
   worklets and unrelated DOM surfaces. Keep the same NDJSON grant, token,
   generation, CSP, egress-abort and process-group kill contract.
3. **Full runtime fork.** Build a separate headless evaluator with a custom
   mini-notation-only parser. **Rejected:** would duplicate the transpiler and
   runtime, violate the no-duplicated-engine boundary, and cannot evaluate
   legitimate Strudel JavaScript compositions.

## Trade-offs

- **Security:** Option 2 removes unused DOM, editor, visual and audio code from
  the page that compiles untrusted `source`, reducing the browser attack surface
  available after a successful script escape. It does **not** make arbitrary
  JavaScript safe or replace Chromium isolation, CSP and egress denial.
- **Maintenance:** Option 2 adds a helper-owned HTML/JS entrypoint and requires
  keeping its module pins aligned with `@strudel/web`; operator REPL parity
  must be tested so muted evaluation does not drift from the audible editor
  runtime.
- **Verification:** Option 2 requires a threat-model amendment in
  `strudel-mcp`, an updated `RUNTIME_A1_PLAN.md`, new deterministic asset
  checks, and re-running `make mcp-runtime-manual` (5 cases) plus the
  independent security re-review before any release.

## Recommendation

If the operator wants to reduce the documented A1 residual attack surface,
choose **Option 2** and authorize a separate implementation phase with its own
threat-model review. If the signed residual risk is acceptable as-is, choose
**Option 1** and close R-143 with that recorded decision. This draft alone does
not change the helper runtime or ADR-0083.
