/**
 * Deterministic specs for mini-notation source-location selection.
 *
 * Checks that a hap's colour-argument location cannot replace the note token
 * when the transpiler supplies the mini-notation ranges. Pure Node checks with
 * plain objects; no browser, helper process or visible window is involved.
 *
 * @module tests.helper.mini-location
 */
import assert from 'node:assert/strict';

import { MAX_MINI_LOCATIONS, selectMiniLocation } from '../../runtime-helper/public/mini-location.mjs';

/** Source-range selection cases for pattern events. */
export default [
  {
    name: 'mini-location selection falls back safely',
    fn() {
      assert.equal(selectMiniLocation(null, null), null, 'no locations yields null');
      assert.equal(selectMiniLocation([], [[1, 2]]), null, 'empty locations yields null');
      assert.equal(selectMiniLocation([{ start: 1, end: 2 }], null).start, 1,
        'a single location is returned unchanged');
      assert.equal(selectMiniLocation([{ start: 4, end: 5 }], []).end, 5,
        'an empty mini list still returns a usable location');
      assert.equal(selectMiniLocation([{ start: 'x' }, { start: 3, end: 4 }], [[3, 4]]).start, 3,
        'malformed ranges are skipped');
    },
  },
  {
    name: 'mini-location selection prefers the note token over chained arguments',
    fn() {
      const locations = [{ start: 29, end: 33 }, { start: 9, end: 10 }, { start: 34, end: 41 }];
      const miniLocations = [[7, 8], [9, 10], [11, 12]];
      const chosen = selectMiniLocation(locations, miniLocations);
      assert.deepEqual(chosen, { start: 9, end: 10 }, 'the colour argument does not win');
      assert.equal(locations[0].start, 29, 'inputs are not mutated');
      const none = selectMiniLocation([{ start: 29, end: 33 }], miniLocations);
      assert.deepEqual(none, { start: 29, end: 33 }, 'unmatched haps fall back');
      const narrow = selectMiniLocation([{ start: 29, end: 33 }, { start: 9, end: 10 }]);
      assert.deepEqual(narrow, { start: 9, end: 10 },
        'without mini ranges the narrowest note token beats the colour argument');
      const tie = selectMiniLocation([{ start: 20, end: 21 }, { start: 9, end: 10 }]);
      assert.deepEqual(tie, { start: 9, end: 10 }, 'equal widths choose the earliest range');
    },
  },
  {
    name: 'mini-location selection accepts both range shapes and bounds its set',
    fn() {
      const chosen = selectMiniLocation(
        [{ start: 2, end: 3 }, { start: 5, end: 6 }],
        [{ start: 5, end: 6 }, null, [NaN, 4]],
      );
      assert.deepEqual(chosen, { start: 5, end: 6 }, 'object and array ranges both match');
      const oversized = Array.from({ length: MAX_MINI_LOCATIONS + 1 }, (_, index) => [index, index + 1]);
      oversized[MAX_MINI_LOCATIONS] = [5000, 5001];
      const capped = selectMiniLocation(
        [{ start: 7, end: 8 }, { start: 5000, end: 5001 }], oversized,
      );
      assert.deepEqual(capped, { start: 7, end: 8 }, 'a range beyond the cap is not matched');
    },
  },
];
