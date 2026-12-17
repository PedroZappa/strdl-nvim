/**
 * Deterministic tests for analyser silence detection.
 *
 * Exercises the pure `analyserSilent` helper against missing, empty and
 * non-array inputs, all-zero and sub-threshold data, non-finite samples and a
 * sparse buffer whose loud spike falls outside the sampled positions. These
 * are gating specs: pure local computation with no real browser, audio device,
 * LSP server or network access.
 *
 * @module tests.helper.analyser-silence
 */
import assert from 'node:assert/strict';

import { analyserSilent } from '../../runtime-helper/public/analyser-silence.mjs';

/**
 * Typed alias for the silence detector, which accepts any analyser input.
 *
 * @type {function(unknown=): boolean}
 */
const isSilent = /** @type {function(unknown=): boolean} */ (/** @type {unknown} */ (analyserSilent));


export default [
  {
    name: 'missing, empty and non-array analyser data counts as silence',
    fn() {
      assert.equal(isSilent(), true);
      assert.equal(isSilent(null), true);
      assert.equal(isSilent({}), true);
      assert.equal(isSilent(new Float32Array(0)), true);
      assert.equal(isSilent([]), true);
    },
  },
  {
    name: 'analyser silence uses a bounded sampled threshold',
    fn() {
      assert.equal(isSilent(new Float32Array(1024)), true, 'all-zero data is silent');
      assert.equal(isSilent([0.001, -0.001, 0]), true, 'values below threshold are silent');
      assert.equal(isSilent([0, 0.002, 0]), true, 'the threshold is inclusive');
      assert.equal(isSilent([0, 0.0021, 0]), false, 'a loud sample is audible');
      assert.equal(isSilent([Number.NaN, Number.POSITIVE_INFINITY]), true,
        'non-finite samples alone are silent');
      const sparse = new Float32Array(1024);
      sparse[1] = 0.5;
      assert.equal(isSilent(sparse), true, 'an unsampled spike does not force live frames');
      sparse[0] = 0.5;
      assert.equal(isSilent(sparse), false, 'a sampled spike is live');
    },
  },
];
