/**
 * Deterministic unit gate for punchcard painter options and negative haps.
 *
 * Exercises the pinned defaults and fixed timeframe, forwarding of user
 * settings, removal of the REPL tag filter, input immutability and rejection of
 * non-object settings, plus the shared `hideNegativeHaps()` helper. All inputs
 * are plain objects and arrays; no real browser, visible window, LSP server,
 * Telescope picker, network access or telemetry is involved in the gate.
 *
 * @module tests.helper.punchcard-options
 */
import assert from 'node:assert/strict';

import {
  PUNCHCARD_DEFAULTS,
  PUNCHCARD_TIMEFRAME,
  punchcardOptions,
} from '../../runtime-helper/public/punchcard-options.mjs';

import { hideNegativeHaps } from '../../runtime-helper/public/pianoroll-window.mjs';


/**
 * Punchcard settings that survive the option parser.
 *
 * @typedef {object} PunchcardSettings
 * @property {number} fold - Punchcard fold count.
 * @property {string} color - Stroke colour.
 * @property {number} labels - Label count.
 * @property {number} cycles - Cycle count.
 * @property {number} playhead - Playhead position.
 * @property {boolean} hideNegative - Whether negative haps are hidden.
 */

/**
 * Typed alias for the option parser, which accepts non-object input too.
 *
 * @type {function(unknown=): PunchcardSettings}
 */
const forwardPunchcardOptions = /** @type {function(unknown=): PunchcardSettings} */ (/** @type {unknown} */ (punchcardOptions));

/** Punchcard option normalisation and negative-onset filtering cases. */
export default [
  {
    name: 'punchcard-options defaults fold and keeps the fixed timeframe',
    fn() {
      assert.deepEqual(PUNCHCARD_DEFAULTS, { fold: 1 });
      assert.deepEqual(PUNCHCARD_TIMEFRAME, [-2, 2]);
      assert.deepEqual(forwardPunchcardOptions(), { fold: 1 });
      assert.deepEqual(forwardPunchcardOptions(null), { fold: 1 }, 'non-object options are safe');
    },
  },
  {
    name: 'punchcard-options drops the tag filter that would remove every note',
    fn() {
      const options = {
        id: 3, color: '#ff0000', fold: 0, labels: 1,
        cycles: 8, playhead: 0.25, hideNegative: true,
      };
      const forwarded = forwardPunchcardOptions(options);
      assert.equal('id' in forwarded, false, 'the REPL tag is not forwarded');
      assert.equal(forwarded.fold, 0, 'user fold overrides the default');
      assert.equal(forwarded.color, '#ff0000', 'other settings survive');
      assert.equal(forwarded.labels, 1);
      assert.equal(forwarded.cycles, 8, 'cycles stays present but is overridden by the painter timeframe');
      assert.equal(forwarded.playhead, 0.25, 'playhead stays present for the same reason');
      assert.equal(forwarded.hideNegative, true);
      assert.equal(options.id, 3, 'input is not mutated');
    },
  },
  {
    name: 'punchcard hideNegative drops pre-cycle-zero haps',
    fn() {
      const haps = [
        { whole: { begin: { valueOf: () => -1 } } },
        { whole: { begin: { valueOf: () => 0.25 } } },
      ];
      const kept = hideNegativeHaps(haps, forwardPunchcardOptions({ hideNegative: true }));
      assert.equal(kept.length, 1, 'negative-onset hap is removed');
      assert.equal(kept[0], haps[1], 'positive-onset hap survives');
    },
  },
  {
    name: 'punchcard-options never invents keys from invalid input',
    fn() {
      assert.deepEqual(forwardPunchcardOptions('not-object'), { fold: 1 });
      const forwarded = forwardPunchcardOptions([1, 2]);
      assert.deepEqual(forwarded, { fold: 1 }, 'arrays are not treated as settings objects');
    },
  },
];
