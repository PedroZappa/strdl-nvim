/**
 * Deterministic specs for the `_spectrum` scrolling waterfall geometry.
 *
 * Checks the pinned `@strudel/web@1.4.0` `Kx` / `W.prototype.spectrum`
 * contract: horizontal shift by `speed`, logarithmic bar spacing, `min`/`max`
 * dB bounds, `color`, and upstream no-op status of `thickness` and `smear`.
 * No browser, audio runtime or network is involved.
 *
 * @module tests.helper.spectrum-waterfall
 */
import assert from 'node:assert/strict';
import {
  BAR_HEIGHT,
  waterfallFrame,
  waterfallOptions,
} from '../../runtime-helper/public/spectrum-waterfall.mjs';

/**
 * Build a deterministic frequency dB sample array.
 *
 * @param {number} count - Number of bins.
 * @returns {Float32Array} Values rising monotonically from -90 to -10 dB.
 * @private
 */
function samples(count) {
  return Float32Array.from({ length: count }, (_, index) =>
    -90 + (80 * index) / Math.max(1, count - 1));
}

export default [
  {
    name: 'waterfall defaults mirror upstream Kx',
    fn() {
      const options = waterfallOptions();
      assert.equal(options.thickness, 3);
      assert.equal(options.speed, 1);
      assert.equal(options.min, -80);
      assert.equal(options.max, 0);
      assert.equal(options.color, 'white');
      const frame = waterfallFrame(samples(64));
      assert.equal(frame.shift, 1);
      assert.equal(frame.bars.length, 64);
      assert.equal(frame.bars[0].height, BAR_HEIGHT);
      assert.equal(frame.bars[0].alpha, 0, 'below min dB is clamped to zero');
      assert.ok(frame.bars[63].alpha > 0.8, 'near max dB is nearly opaque');
    },
  },
  {
    name: 'speed shifts history and bounds bar width',
    fn() {
      assert.equal(waterfallFrame(samples(32), { speed: 7 }).shift, 7);
      assert.equal(waterfallFrame(samples(32), { speed: 7 }).bars[0].width, 7);
      assert.equal(waterfallOptions({ speed: 999 }).speed, 64);
      assert.equal(waterfallOptions({ speed: -3 }).speed, 1);
      assert.equal(waterfallOptions({ speed: 'abc' }).speed, 1);
    },
  },
  {
    name: 'min/max normalize inverted bounds and gate alpha',
    fn() {
      const options = waterfallOptions({ min: -20, max: -60 });
      assert.equal(options.min, -60);
      assert.equal(options.max, -20);
      const frame = waterfallFrame(samples(32), { min: -60, max: -20 });
      assert.equal(frame.bars[0].alpha, 0);
      assert.equal(frame.bars[31].alpha, 1);
      const above = waterfallFrame(samples(32), { min: -10, max: 0 });
      assert.ok(above.bars.every((bar) => bar.alpha === 0));
    },
  },
  {
    name: 'logarithmic bar spacing and colour survive capped bins',
    fn() {
      const frame = waterfallFrame(samples(4096), { color: '#ffdd00' });
      assert.equal(frame.bars.length, 2048, 'bins are bounded');
      assert.equal(frame.color, '#ffdd00');
      assert.ok(frame.bars[0].y > frame.bars[2047].y,
        'higher bins paint higher on the canvas');
      assert.equal(waterfallFrame(null).bars.length, 0);
      assert.equal(waterfallFrame('noise').bars.length, 0);
    },
  },
  {
    name: 'thickness and smear remain upstream no-ops for spectrum',
    fn() {
      const plain = waterfallFrame(samples(32));
      const styled = waterfallFrame(samples(32), {
        thickness: 12, smear: 0.9,
      });
      assert.deepEqual(styled, plain,
        'thickness and smear do not alter waterfall geometry');
      assert.equal(waterfallOptions({ color: 42 }).color, 'white');
    },
  },
];
