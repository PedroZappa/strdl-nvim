/**
 * Deterministic unit gate for `_pitchwheel` painter option forwarding.
 *
 * Exercises `pitchwheelOptions()` with plain objects, arrays and null to pin
 * which settings reach the painter, how flags and bounded numbers are coerced,
 * and that invalid or unknown keys fall back to upstream defaults. No DOM,
 * canvas, haps, real browser, LSP server, Telescope picker, network access or
 * telemetry is involved, so the cases are safe in the required local gate.
 *
 * @module tests.helper.pitchwheel-options
 */
import assert from 'node:assert/strict';

import { pitchwheelOptions } from '../../runtime-helper/public/pitchwheel-options.mjs';

/** Painter-option forwarding and coercion cases for `_pitchwheel`. */
export default [
  {
    name: 'pitchwheel defaults stay with the pinned painter',
    fn() {
      assert.deepEqual(pitchwheelOptions(), {});
      assert.deepEqual(pitchwheelOptions(null), {});
      assert.deepEqual(pitchwheelOptions([]), {});
      assert.deepEqual(pitchwheelOptions({ id: '_pitchwheel:0', ctx: {}, haps: [] }), {},
        'tag, canvas and haps are never forwarded as painter options');
    },
  },
  {
    name: 'pitchwheel forwards valid painter options and bounds numbers',
    fn() {
      assert.deepEqual(pitchwheelOptions({
        hapcircles: true, circle: 1, edo: 24, root: 60, thickness: 5,
        hapRadius: 9, mode: 'polygon', margin: 12,
      }), {
        hapcircles: true, circle: true, edo: 24, root: 60, thickness: 5,
        hapRadius: 9, mode: 'polygon', margin: 12,
      });
      assert.deepEqual(pitchwheelOptions({ hapcircles: false, circle: false }),
        { hapcircles: false, circle: false }, 'explicit false disables both marks');
      assert.deepEqual(pitchwheelOptions({ edo: 0, root: -1, thickness: 0, hapRadius: 0, margin: -5 }),
        {}, 'out-of-range low values fall back to painter defaults');
      assert.deepEqual(pitchwheelOptions({ edo: 99, root: 200, thickness: 99, hapRadius: 99, margin: 200 }),
        { thickness: 99 }, 'only thickness accepts large canvas-sized values');
      assert.equal(pitchwheelOptions({ edo: 12.7 }).edo, 13, 'edo is an integer count');
      assert.equal(pitchwheelOptions({ thickness: 55 }).thickness, 55,
        'a large stroke width reaches the pinned painter as it does in the web REPL');
    },
  },
  {
    name: 'pitchwheel drops invalid and unknown options',
    fn() {
      assert.deepEqual(pitchwheelOptions({
        edo: 'x', root: NaN, thickness: Infinity, hapRadius: null,
        margin: 'wide', mode: 'wheel', unknown: 1,
      }), {}, 'invalid values fall back to upstream defaults');
      assert.deepEqual(pitchwheelOptions({ mode: 'flake' }), { mode: 'flake' });
      assert.deepEqual(pitchwheelOptions({ hapcircles: 'true', circle: 'yes' }), {},
        'string flags are not treated as booleans');
    },
  },
];
