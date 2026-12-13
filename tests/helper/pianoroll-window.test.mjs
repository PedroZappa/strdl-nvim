/**
 * Deterministic unit gate for the pinned pianoroll window wrapper.
 *
 * Exercises `pianorollWindow()` for its default, cycle-relative, playhead and
 * overscan behaviour, including per-option finite-value fallback and the hard
 * span bound, and `hideNegativeHaps()` for inert and negative-onset filtering.
 * All inputs are plain objects and arrays, so the cases are local and
 * reproducible: no real browser, visible window, LSP server, Telescope picker,
 * network access or telemetry is involved in this gating spec.
 *
 * @module tests.helper.pianoroll-window
 */
import assert from 'node:assert/strict';
import { pianorollWindow, hideNegativeHaps } from '../../runtime-helper/public/pianoroll-window.mjs';

/**
 * Assert that two numbers agree within a tight floating-point tolerance.
 *
 * Used for window bounds where arithmetic may differ by a few ulps. A
 * difference of 1e-9 or more throws an AssertionError carrying `label`, so a
 * failure names the exact bound being checked.
 *
 * @param {number} actual - Computed window bound.
 * @param {number} expected - Expected window bound.
 * @param {string} label - Case label included in the failure message.
 * @returns {undefined} No value; a mismatch throws instead.
 */
const near = (actual, expected, label) => {
  assert.ok(Math.abs(actual - expected) < 1e-9, `${label}: expected ${expected}, got ${actual}`);
};

/** Pianoroll window geometry and negative-hap filtering cases. */
export default [
  {
    name: 'pianoroll window matches the pinned wrapper defaults',
    fn() {
      const window = pianorollWindow();
      near(window.lookbehind, -2, 'default lookbehind');
      near(window.lookahead, 2, 'default lookahead');
    },
  },
  {
    name: 'pianoroll window follows cycles and playhead',
    fn() {
      let window = pianorollWindow({ cycles: 1 });
      near(window.lookbehind, -0.5, 'one-cycle lookbehind');
      near(window.lookahead, 0.5, 'one-cycle lookahead');

      window = pianorollWindow({ cycles: 8, playhead: 0 });
      near(window.lookbehind, 0, 'early playhead has no lookbehind');
      near(window.lookahead, 8, 'early playhead spans forward');

      window = pianorollWindow({ cycles: 8, playhead: 1 });
      near(window.lookbehind, -8, 'late playhead spans backwards');
      near(window.lookahead, 0, 'late playhead has no lookahead');

      window = pianorollWindow({ cycles: 0 });
      near(window.lookbehind, 0, 'zero cycles has no lookbehind');
      near(window.lookahead, 0, 'zero cycles has no lookahead');
    },
  },
  {
    name: 'pianoroll window applies overscan to both ends',
    fn() {
      let window = pianorollWindow({ overscan: 2 });
      near(window.lookbehind, -4, 'overscanned lookbehind');
      near(window.lookahead, 4, 'overscanned lookahead');

      window = pianorollWindow({ cycles: 8, playhead: 0.25, overscan: 1 });
      near(window.lookbehind, -3, 'combined lookbehind');
      near(window.lookahead, 7, 'combined lookahead');
    },
  },
  {
    name: 'pianoroll window falls back per non-finite option and bounds spans',
    fn() {
      const window = pianorollWindow({ cycles: 'nope', playhead: NaN, overscan: '1' });
      near(window.lookbehind, -2 - 1, 'invalid cycles/playhead fall back, valid overscan applies');
      near(window.lookahead, 2 + 1, 'invalid playhead falls back, valid overscan applies');

      const huge = pianorollWindow({ cycles: 1e6, playhead: 1, overscan: 1e6 });
      assert.equal(huge.lookbehind, -512, 'lookbehind is bounded');
      assert.equal(huge.lookahead, 512, 'lookahead is bounded');
    },
  },
  {
    name: 'hideNegativeHaps is inert unless enabled',
    fn() {
      const haps = [{ whole: { begin: -1 } }, { whole: { begin: 2 } }];
      assert.equal(hideNegativeHaps(haps), haps, 'disabled returns the original array');
      assert.equal(hideNegativeHaps(haps, { hideNegative: false }), haps, 'false is inert');
      assert.equal(hideNegativeHaps(null, { hideNegative: true }), null, 'non-array input is inert');
    },
  },
  {
    name: 'hideNegativeHaps drops only negative absolute onsets',
    fn() {
      const visible = { whole: { begin: 0 } };
      const later = { whole: { begin: 2.5 } };
      const missing = {};
      const fraction = { whole: { begin: { valueOf: () => -0.25 } } };
      const haps = [fraction, visible, later, missing];
      assert.deepEqual(hideNegativeHaps(haps, { hideNegative: true }), [visible, later, missing],
        'negative onsets are removed, zero/future/missing onsets stay');
    },
  },
];
