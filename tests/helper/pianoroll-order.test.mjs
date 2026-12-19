/**
 * Gating specs for chronological pianoroll hap ordering.
 *
 * The pinned painter inherits a colour from the previous hap when the current
 * one has none, so source-grouped haps can collapse a stacked voice to one
 * colour. These specs check the pure ordering helper and the resulting
 * effective colours without a browser or a real WebGL context.
 *
 * @module tests.helper.pianoroll-order
 */

import assert from 'node:assert/strict';
import { sortHapsByOnset } from '../../runtime-helper/public/pianoroll-order.mjs';

/**
 * Hap-like test object with a stable label.
 *
 * @typedef {object} TestHap
 * @property {{begin: {valueOf: () => number}}} [whole] - Whole span.
 * @property {string|null} [color] - Optional hap colour.
 * @property {number} [begin] - Plain-number onset fallback.
 * @property {string} label - Stable identifier for assertions.
 */

/**
 * Build a hap-like object with a Strudel-style fractional onset.
 *
 * @param {number} onset - Absolute onset in cycles.
 * @param {string|null} color - Optional hap colour.
 * @param {string} label - Stable identifier used by assertions.
 * @returns {TestHap} Hap-like object accepted by the ordering helper.
 * @private
 */
function hap(onset, color, label) {
  return {
    whole: { begin: { valueOf: () => onset } },
    color,
    label,
  };
}

/**
 * Minimal colour-bearing shape accepted by the simulation.
 *
 * @typedef {object} ColorHap
 * @property {string|null} [color] - Optional hap colour.
 * @property {string} [label] - Stable identifier for assertions.
 */

/**
 * Mirror the painter's running-colour rule for an ordered hap list.
 *
 * @param {ColorHap[]} haps - Haps in painter order.
 * @returns {Array<string|null>} Effective colour for each hap.
 * @private
 */
function effectiveColors(haps) {
  /** @type {string|null} */
  let current = null;
  return haps.map((item) => {
    if (item.color) current = item.color;
    return current;
  });
}

export default [
  {
    name: 'pianoroll orders grouped haps by onset with stable ties',
    fn() {
      const notes = [
        hap(0, 'cyan', 'n0'), hap(0.25, 'magenta', 'n1'),
        hap(0.5, 'cyan', 'n2'), hap(0.75, 'magenta', 'n3'),
      ];
      const drums = [
        hap(0, null, 'd0'), hap(0.5, null, 'd1'), hap(1, null, 'd2'),
      ];
      const ordered = sortHapsByOnset([...notes, ...drums]);
      assert.deepEqual(ordered.map((item) => item.label),
        ['n0', 'd0', 'n1', 'n2', 'd1', 'n3', 'd2'],
        'voices interleave by onset and ties keep notes first');
      assert.equal(ordered[0], notes[0], 'hap objects are reused');
    },
  },
  {
    name: 'pianoroll ordering restores both stacked voice colours',
    fn() {
      const notes = [
        hap(0, 'cyan', 'n0'), hap(0.25, 'magenta', 'n1'),
        hap(0.5, 'cyan', 'n2'), hap(0.75, 'magenta', 'n3'),
      ];
      const drums = [
        hap(0, null, 'd0'), hap(0.5, null, 'd1'), hap(1, null, 'd2'),
      ];
      const grouped = effectiveColors([...notes, ...drums]);
      assert.ok(grouped.slice(notes.length).every((color) => color === 'magenta'),
        'source-grouped haps collapse every drum to the last note colour');
      const ordered = effectiveColors(sortHapsByOnset([...notes, ...drums]));
      const drumColors = ordered.slice(notes.length);
      assert.ok(drumColors.includes('cyan') && drumColors.includes('magenta'),
        'chronological haps give drums both note colours');
    },
  },
  {
    name: 'pianoroll ordering tolerates plain and missing onsets',
    fn() {
      const input = [
        { begin: 2, label: 'plain' },
        { label: 'none' },
        hap(1, null, 'fraction'),
      ];
      const ordered = sortHapsByOnset(input);
      assert.deepEqual(ordered.map((item) => item.label),
        ['none', 'fraction', 'plain'],
        'missing onset sorts first, fractions and numbers sort numerically');
      assert.equal(sortHapsByOnset([]).length, 0, 'empty input stays empty');
    },
  },
];
