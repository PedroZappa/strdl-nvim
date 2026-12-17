/**
 * Deterministic gating specs for generated spectrum-frame payloads.
 *
 * Validates the option bounds and dB-to-rectangle geometry that the helper
 * sends to the hidden engine against the pinned painter's contract, including
 * no-op keys, silent baselines and capped bins. Frames are computed from fixed
 * numeric arrays and painted into an in-memory fake canvas context — never a
 * real browser capture. No LSP server, network or audio runtime is involved.
 *
 * @module tests.helper.spectrum-frame
 */
import assert from 'node:assert/strict';

import {
  SPECTRUM_DEFAULTS,
  SPECTRUM_NO_OPS,
  paintSpectrum,
  spectrumGeometry,
  spectrumOptions,
} from '../../runtime-helper/public/spectrum-frame.mjs';


/**
 * Spectrum settings returned by the option parser.
 *
 * @typedef {object} SpectrumSettings
 * @property {string} color - Bar colour.
 * @property {number} scale - Vertical scale.
 * @property {number} pos - Vertical position.
 * @property {number} lean - Bin lean.
 * @property {number} min - Lower dB bound.
 * @property {number} max - Upper dB bound.
 * @property {number} width - Canvas width.
 * @property {number} height - Canvas height.
 * @property {number} speed - Painted speed, kept as a no-op key.
 */

/**
 * One painted spectrum bar.
 *
 * @typedef {object} SpectrumBar
 * @property {number} x - Bar left edge.
 * @property {number} y - Bar top edge.
 * @property {number} height - Bar height.
 */

/**
 * Frame produced by the spectrum geometry builder.
 *
 * @typedef {object} SpectrumFrame
 * @property {Array<SpectrumBar>} bars - Painted bars.
 * @property {{baseline: boolean, bins: number, reason?: string, noOps?: string[]}} meta - Frame metadata.
 */

/**
 * Typed alias for the option parser used with non-object input too.
 *
 * @type {function(unknown=): SpectrumSettings}
 */
const readSpectrumOptions = /** @type {function(unknown=): SpectrumSettings} */ (/** @type {unknown} */ (spectrumOptions));

/**
 * Typed alias for the spectrum geometry builder.
 *
 * @type {function(unknown, unknown=): SpectrumFrame}
 */
const buildSpectrumGeometry = /** @type {function(unknown, unknown=): SpectrumFrame} */ (/** @type {unknown} */ (spectrumGeometry));

/**
 * Typed alias for the spectrum painter used with a fake canvas context.
 *
 * @type {function(object, object, object=): object}
 */
const paintFrame = /** @type {function(object, object, object=): object} */ (/** @type {unknown} */ (paintSpectrum));

/**
 * Build an in-memory canvas context that records painted rectangles.
 *
 * Replaces the browser 2D context with a plain object so painting can be
 * checked deterministically without a visible window or real browser capture.
 *
 * @returns {{fillStyle: unknown, rects: Array<number[]>, fillRect: Callable}} Fake
 *   context whose `rects` accumulate every `fillRect` argument tuple.
 */
function fakeContext() {
  return {
    fillStyle: null,
    rects: [],
    /**
     * Record one rectangle instead of painting it on a real canvas.
     *
     * @param {...number} args - Rectangle coordinates and size in canvas units.
     * @returns {void} Nothing; the arguments are appended to `rects`.
     */
    fillRect(...args) {
      this.rects.push(args);
    },
  };
}

export default [
  {
    name: 'spectrum options mirror the pinned painter and bound invalid values',
    fn() {
      const defaults = readSpectrumOptions();
      assert.equal(defaults.color, SPECTRUM_DEFAULTS.color);
      assert.equal(defaults.scale, 0.25);
      assert.equal(defaults.pos, 0.75);
      assert.equal(defaults.lean, 0.5);
      assert.equal(defaults.min, -80);
      assert.equal(defaults.max, 0);
      assert.equal(defaults.width, 200);
      assert.equal(defaults.height, 200);
      assert.deepEqual(SPECTRUM_NO_OPS, ['thickness', 'speed', 'smear']);

      const bounded = readSpectrumOptions({
        color: '', scale: -2, pos: 4, lean: -9, min: 10, max: 10,
        width: 12.9, height: 0, thickness: NaN, speed: 7, smear: -3,
      });
      assert.equal(bounded.color, 'white');
      assert.equal(bounded.scale, SPECTRUM_DEFAULTS.scale, 'an invalid scale falls back, not to zero bars');
      assert.equal(bounded.pos, SPECTRUM_DEFAULTS.pos);
      assert.equal(bounded.lean, SPECTRUM_DEFAULTS.lean);
      assert.equal(bounded.min, SPECTRUM_DEFAULTS.min, 'an empty dB range uses the default window');
      assert.equal(bounded.max, SPECTRUM_DEFAULTS.max);
      assert.equal(bounded.width, 12);
      assert.equal(bounded.height, 1);
      assert.equal(bounded.speed, 7);
      assert.deepEqual(readSpectrumOptions(null).min, -80);
      assert.deepEqual(
        buildSpectrumGeometry([-40], { scale: -1, pos: 5, lean: 9 }).bars,
        buildSpectrumGeometry([-40]).bars,
        'the operator invalid-values case keeps visible default bars',
      );
    },
  },
  {
    name: 'spectrum geometry maps dB bins to fscope bar rectangles',
    fn() {
      const geometry = buildSpectrumGeometry([-80, -40, 0, 10], { width: 200, height: 200 });
      assert.equal(geometry.bars.length, 4);
      assert.equal(geometry.meta.baseline, false);
      assert.equal(geometry.meta.bins, 4);
      assert.deepEqual(geometry.bars[0], {
        x: 0, y: 150, width: 50, height: 0,
      });
      assert.deepEqual(geometry.bars[1], {
        x: 50, y: 137.5, width: 50, height: 25,
      });
      assert.deepEqual(geometry.bars[2], {
        x: 100, y: 125, width: 50, height: 50,
      });
      assert.deepEqual(geometry.bars[3], {
        x: 150, y: 125, width: 50, height: 50,
      }, 'dB above max clamps to a full bar');
    },
  },
  {
    name: 'spectrum user dB range, scale and lean reach the frame',
    fn() {
      const geometry = buildSpectrumGeometry([-30], {
        min: -40, max: -20, scale: 0.5, pos: 0.6, lean: 0.4,
        width: 100, height: 100,
      });
      assert.deepEqual(geometry.bars[0], { x: 0, y: 50, width: 100, height: 25 });
      const changed = buildSpectrumGeometry([-30], { min: -40, max: -20, scale: 0.9 });
      assert.notEqual(changed.bars[0].height, geometry.bars[0].height);
    },
  },
  {
    name: 'spectrum dB window changes bar height, not just horizontal repetition',
    fn() {
      const samples = [-100, -80, -60];
      const defaultFrame = buildSpectrumGeometry(samples);
      const lowered = buildSpectrumGeometry(samples, { min: -120, max: -60 });
      /**
       * Find the tallest bar in a spectrum frame.
       * @param {SpectrumFrame} frame - Fake spectrum frame.
       * @returns {number} Largest bar height.
       */
      const tallest = (frame) => Math.max(...frame.bars.map((bar) => bar.height));
      assert.ok(tallest(lowered) > tallest(defaultFrame) * 2,
        'the lower window produces visibly taller bars');
      assert.ok(lowered.bars.filter((bar) => bar.height > 0).length
        > defaultFrame.bars.filter((bar) => bar.height > 0).length,
      'the lower window reveals more active bins');
      const aboveSignal = buildSpectrumGeometry(samples, { min: -60, max: -20 });
      assert.equal(aboveSignal.bars.filter((bar) => bar.height > 0).length, 0,
        'a window entirely above the signal has no bars');
    },
  },
  {
    name: 'spectrum samples are capped and silence yields a baseline frame',
    fn() {
      const many = new Float32Array(2048).fill(-40);
      const geometry = buildSpectrumGeometry(many);
      assert.equal(geometry.meta.bins, 1024);
      assert.equal(geometry.bars.length, 1024);

      const empty = buildSpectrumGeometry([]);
      assert.equal(empty.bars.length, 0);
      assert.equal(empty.meta.baseline, true);
      assert.equal(empty.meta.reason, 'no-samples');

      const invalid = buildSpectrumGeometry([Infinity, NaN, undefined]);
      assert.equal(invalid.meta.reason, 'non-finite');
      const partial = buildSpectrumGeometry([-Infinity, -40]);
      assert.equal(partial.meta.bins, 1, 'a non-finite bin paints no bar');
      assert.equal(partial.bars.length, 1);
    },
  },
  {
    name: 'thickness, speed and smear are no-ops on a fresh canvas',
    fn() {
      const samples = [-60, -30, -10];
      const plain = buildSpectrumGeometry(samples);
      const styled = buildSpectrumGeometry(samples, { thickness: 9, speed: 7, smear: 0.9 });
      assert.deepEqual(styled.bars, plain.bars, 'no-op keys cannot change geometry');
      assert.deepEqual(styled.meta.noOps, ['thickness', 'speed', 'smear']);

      const a = fakeContext();
      const b = fakeContext();
      paintFrame(a, plain);
      paintFrame(b, styled, { thickness: 9, speed: 7, smear: 0.9 });
      assert.deepEqual(a.rects, b.rects, 'no-op keys cannot change painted pixels');
      assert.ok(a.rects.length > 0);
    },
  },
  {
    name: 'paintSpectrum fills bars with the configured colour and returns meta',
    fn() {
      const geometry = buildSpectrumGeometry([-80, -40], { color: '#ff0000' });
      const ctx = fakeContext();
      const meta = paintFrame(ctx, geometry, { color: '#ff0000' });
      assert.equal(ctx.fillStyle, '#ff0000');
      assert.equal(ctx.rects.length, 2);
      assert.equal(meta, geometry.meta);
      const baseline = buildSpectrumGeometry([]);
      const silent = fakeContext();
      paintFrame(silent, baseline);
      assert.equal(silent.rects.length, 0, 'a silent baseline draws no bar in the helper');
    },
  },
];
