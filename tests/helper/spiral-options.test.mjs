/**
 * Deterministic gating specs for generated spiral option and segment payloads.
 *
 * Checks the pinned wrapper's defaults, key filtering, polar geometry and
 * per-hap segment fields against the hidden-engine visual contract using
 * hand-built hap fakes. All values are computed locally with no canvas, real
 * browser capture, LSP server, network or audio runtime involved.
 *
 * @module tests.helper.spiral-options
 */
import assert from 'node:assert/strict';

import {
  SPIRAL_CANVAS_DEFAULT,
  SPIRAL_DEFAULTS,
  spiralCanvasSize,
  spiralOptions,
  spiralPoint,
  spiralSegments,
} from '../../runtime-helper/public/spiral-options.mjs';

/**
 * Painter options that survive the spiral option parser.
 *
 * Lists the keys asserted by this suite; the parser may return other keys.
 *
 * @typedef {object} SpiralOptions
 * @property {number} [size] - Canvas-derived size.
 * @property {number} [stretch] - Radial stretch.
 * @property {number} [thickness] - Stroke width.
 * @property {string} [cap] - Line cap style.
 * @property {number} [inset] - Radial inset.
 * @property {string} [playheadColor] - Playhead colour.
 * @property {number} [playheadLength] - Playhead length.
 * @property {number} [playheadThickness] - Playhead stroke width.
 * @property {number} [padding] - Cycle padding.
 * @property {number} [steady] - Rotation steadiness.
 * @property {string} [activeColor] - Active hap colour.
 * @property {string} [inactiveColor] - Inactive hap colour.
 * @property {boolean} [colorizeInactive] - Whether inactive haps are coloured.
 * @property {boolean} [fade] - Whether opacity fades toward the playhead.
 */

/**
 * One rendered spiral segment.
 *
 * @typedef {object} SpiralSegment
 * @property {number} from - Segment start angle.
 * @property {number} to - Segment end angle.
 * @property {string} color - Segment colour.
 * @property {number} opacity - Segment opacity.
 */

/**
 * Geometry produced by the spiral segment builder.
 *
 * @typedef {object} SpiralGeometry
 * @property {number} size - Canvas size.
 * @property {number} rotate - Rotation offset.
 * @property {Array<SpiralSegment>} segments - One segment per usable hap.
 * @property {SpiralSegment} playhead - Playhead marker.
 * @property {{usable: number, haps: number}} meta - Hap accounting.
 */

/**
 * Typed alias for the spiral option parser.
 *
 * @type {function(unknown=): SpiralOptions}
 */
const forwardSpiralOptions = /** @type {function(unknown=): SpiralOptions} */ (/** @type {unknown} */ (spiralOptions));

/**
 * Typed alias for the spiral segment builder.
 *
 * @type {function(unknown, object=): SpiralGeometry}
 */
const buildSpiralSegments = /** @type {function(unknown, object=): SpiralGeometry} */ (/** @type {unknown} */ (spiralSegments));

/**
 * Build a minimal hap fake with a clipped end and an optional value payload.
 *
 * Exposes only the `whole.begin.valueOf()` and `endClipped` fields the spiral
 * segment builder reads, avoiding a dependency on the real Strudel runtime.
 *
 * @param {number} begin - Inclusive cycle begin exposed through `valueOf()`.
 * @param {number} end - Clipped cycle end of the hap.
 * @param {object} [value={}] - Optional payload used for colour lookups.
 * @returns {{whole: object, endClipped: number, value: object}} Hap-shaped fake.
 */
const hap = (begin, end, value = {}) => ({
  whole: { begin: { valueOf: () => begin } },
  endClipped: end,
  value,
});

export default [
  {
    name: 'spiral defaults and canvas size mirror the pinned wrapper',
    fn() {
      assert.equal(SPIRAL_CANVAS_DEFAULT, 275);
      assert.equal(SPIRAL_DEFAULTS.size, 80);
      assert.equal(SPIRAL_DEFAULTS.inset, 3);
      assert.equal(SPIRAL_DEFAULTS.stretch, 1);
      assert.equal(SPIRAL_DEFAULTS.steady, 1);
      assert.equal(spiralCanvasSize(), 275);
      assert.equal(spiralCanvasSize({ size: 300 }), 300);
      assert.equal(spiralCanvasSize({ size: 0 }), 275, 'the REPL treats 0 as a missing size');
      assert.equal(spiralCanvasSize({ size: NaN }), 275);
      assert.equal(spiralCanvasSize({ size: 99999 }), 2000, 'canvas size is bounded');
      assert.equal(forwardSpiralOptions().size, 55, 'the painter receives the canvas fifth');
      assert.equal(forwardSpiralOptions({ size: 300 }).size, 60);
    },
  },
  {
    name: 'spiral options forward valid settings and drop invalid or tag keys',
    fn() {
      const options = forwardSpiralOptions({
        id: '_spiral:0', ctx: {}, width: 500, height: 500,
        stretch: 2, size: 250, thickness: 7, cap: 'round', inset: 5,
        playheadColor: 'red', playheadLength: 0.1, playheadThickness: 3,
        padding: 2, steady: 0.96, activeColor: '#00ff00',
        inactiveColor: '#0000ff', colorizeInactive: true, fade: false,
        unknown: 9,
      });
      assert.equal(options.size, 50);
      assert.equal(options.stretch, 2);
      assert.equal(options.thickness, 7);
      assert.equal(options.cap, 'round');
      assert.equal(options.inset, 5);
      assert.equal(options.playheadColor, 'red');
      assert.equal(options.playheadLength, 0.1);
      assert.equal(options.playheadThickness, 3);
      assert.equal(options.padding, 2);
      assert.equal(options.steady, 0.96);
      assert.equal(options.activeColor, '#00ff00');
      assert.equal(options.inactiveColor, '#0000ff');
      assert.equal(options.colorizeInactive, true);
      assert.equal(options.fade, false);
      for (const dropped of ['id', 'ctx', 'width', 'height', 'unknown']) {
        assert.ok(!Object.hasOwn(options, dropped), `${dropped} is not forwarded`);
      }

      const invalid = forwardSpiralOptions({
        stretch: -5, thickness: NaN, cap: 'diamond', inset: Infinity,
        playheadColor: '', activeColor: 4, fade: 'no', colorizeInactive: null,
      });
      assert.ok(!Object.hasOwn(invalid, 'stretch'));
      assert.ok(!Object.hasOwn(invalid, 'thickness'));
      assert.ok(!Object.hasOwn(invalid, 'cap'));
      assert.ok(!Object.hasOwn(invalid, 'inset'));
      assert.ok(!Object.hasOwn(invalid, 'playheadColor'));
      assert.ok(!Object.hasOwn(invalid, 'activeColor'));
      assert.ok(!Object.hasOwn(invalid, 'fade'));
      assert.ok(!Object.hasOwn(invalid, 'colorizeInactive'));

      const clamped = forwardSpiralOptions({ stretch: 100, inset: 999, thickness: 9999 });
      assert.equal(clamped.stretch, 64);
      assert.equal(clamped.inset, 64);
      assert.equal(clamped.thickness, 2000);
    },
  },
  {
    name: 'spiral point geometry matches the pinned polar painter',
    fn() {
      const center = 137.5;
      assert.deepEqual(spiralPoint(1), [center, 82.5], 'one turn points upward');
      assert.deepEqual(spiralPoint(0.5), [center, 165]);
      const stretched = spiralPoint(0.5, { stretch: 2 });
      assert.deepEqual(stretched, [center, 110], 'stretch changes the rotation');
      assert.notDeepEqual(stretched, spiralPoint(0.5));
      const rotated = spiralPoint(0.5, { rotate: 0.25 });
      assert.notDeepEqual(rotated, spiralPoint(0.5), 'steady * time rotates the arm');
      assert.ok(spiralPoint(2)[1] < spiralPoint(1)[1], 'outer turns reach further from centre');
    },
  },
  {
    name: 'spiral segments apply inset, padding, colours, fade and steady',
    fn() {
      const event = hap(0.5, 1.5, { color: 'blue' });
      const geometry = buildSpiralSegments([event], {
        size: 200, time: 0.25, drawTime: [-2, 2], inset: 3, padding: 2,
        steady: 0.5, playheadLength: 0.05, playheadColor: 'red',
      });
      assert.equal(geometry.size, 200);
      assert.equal(geometry.rotate, 0.125);
      assert.equal(geometry.segments.length, 1);
      assert.deepEqual(geometry.segments[0], {
        from: 3.25, // 0.5 - 0.25 + 3
        to: 2.25, // 1.5 - 0.25 + 3 - 2
        color: 'blue',
        opacity: 0.875, // 1 - |0.5 - 0.25| / 2
      });
      assert.deepEqual(geometry.playhead, { from: 2.95, to: 3, color: 'red', opacity: 1 });

      const noFade = buildSpiralSegments([event], { time: 0.25, fade: false });
      assert.equal(noFade.segments[0].opacity, 1);
      const colored = buildSpiralSegments([event], { time: 0.25, colorizeInactive: true });
      assert.equal(colored.segments[0].color, 'blue', 'colorizeInactive forces the hap colour');
      const active = buildSpiralSegments([hap(0, 1)], { time: 0.5, activeColor: '#abcdef' });
      assert.equal(active.segments[0].color, '#abcdef');
    },
  },
  {
    name: 'spiral geometry bounds malformed input and uses wrapper fallbacks',
    fn() {
      const event = hap(1, 2);
      const base = buildSpiralSegments([event], { time: 0 });
      assert.equal(base.segments[0].from, 4);
      assert.equal(base.segments[0].to, 5);
      const loweredInset = buildSpiralSegments([event], { time: 0, inset: 1 });
      assert.equal(loweredInset.segments[0].from, 2);
      assert.ok(loweredInset.segments[0].from < base.segments[0].from);

      const invalid = buildSpiralSegments([event], {
        time: 0, stretch: NaN, inset: Infinity, steady: 'bad', padding: NaN,
      });
      assert.equal(invalid.rotate, 0, 'invalid steady falls back to no rotation');
      assert.deepEqual(invalid.segments[0], base.segments[0],
        'invalid geometry keys do not alter the default frame');

      const malformed = buildSpiralSegments([null, { whole: {}, endClipped: 1 }, hap(NaN, 2)], {});
      assert.equal(malformed.meta.usable, 0);
      assert.equal(malformed.segments.length, 0);
      assert.equal(buildSpiralSegments(null).meta.haps, 0);
    },
  },
];
