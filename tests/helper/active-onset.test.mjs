/**
 * Deterministic specs for the source-highlight current-onset rule.
 *
 * The hidden page polls pattern events at `visual.image.fps`, which is slower
 * than fast mini-notation notes. A note whose onset happened since the previous
 * poll still gets its source token highlighted even if its short duration has
 * already ended; a note already sounding stays highlighted. Pure and free of
 * browser, editor, network and timer dependencies.
 *
 * @module tests.helper.active-onset
 */
import assert from 'node:assert/strict';

import { isSourceCurrent } from '../../runtime-helper/public/active-onset.mjs';

/**
 * Typed alias for the onset check used with deliberately malformed haps.
 *
 * @type {function(unknown, number, number|null): boolean}
 */
const checkSourceCurrent = /** @type {function(unknown, number, number|null): boolean} */ (/** @type {unknown} */ (isSourceCurrent));


/** Current-onset selection across sparse polls. */
export default [
  {
    name: 'a note that started since the previous poll is still current',
    fn() {
      const note = { begin: 1.02, end: 1.05, active: false, hasOnset: true };
      assert.equal(checkSourceCurrent(note, 1.08, 1.00), true,
        'the 36-note last note lights up at the next poll');
    },
  },
  {
    name: 'a note already sounding is current',
    fn() {
      const note = { begin: 1.02, end: 1.06, active: true, hasOnset: true };
      assert.equal(checkSourceCurrent(note, 1.04, 1.00), true,
        'active notes keep their mark');
    },
  },
  {
    name: 'future and stale onsets are not current',
    fn() {
      const future = { begin: 1.10, end: 1.14, active: false, hasOnset: true };
      const stale = { begin: 0.98, end: 1.01, active: false, hasOnset: true };
      assert.equal(checkSourceCurrent(future, 1.08, 1.04), false, 'future notes stay dark');
      assert.equal(checkSourceCurrent(stale, 1.08, 1.04), false, 'old notes do not relight');
    },
  },
  {
    name: 'sustained non-onset haps stay current while sounding',
    fn() {
      const held = { begin: 0.90, end: 1.20, active: true, hasOnset: false };
      assert.equal(checkSourceCurrent(held, 1.08, 1.04), true,
        'a held note is highlighted without a fresh onset');
      const ended = { begin: 0.90, end: 1.00, active: false, hasOnset: false };
      assert.equal(checkSourceCurrent(ended, 1.08, 1.04), false,
        'an ended fragment adds no mark');
    },
  },
  {
    name: 'unknown or missing previous time yields no recent-onset marks',
    fn() {
      const note = { begin: 1.02, end: 1.05, active: false, hasOnset: true };
      assert.equal(checkSourceCurrent(note, 1.08, null), false, 'first poll has no interval');
      assert.equal(checkSourceCurrent(note, 1.08, Number.NaN), false, 'invalid previous time');
      assert.equal(checkSourceCurrent(note, Number.NaN, 1.04), false, 'invalid current time');
    },
  },
  {
    name: 'malformed events never become current',
    fn() {
      assert.equal(checkSourceCurrent(null, 1.08, 1.04), false, 'nil event');
      assert.equal(checkSourceCurrent({}, 1.08, 1.04), false, 'missing boundaries');
      assert.equal(checkSourceCurrent({ begin: 'x', end: 1.05 }, 1.08, 1.04), false,
        'non-numeric onset');
    },
  },
];
