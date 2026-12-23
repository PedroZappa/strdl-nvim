/**
 * Deterministic unit gate for scope analyser id rewriting and frame rendering.
 *
 * Covers analyser id assignment in patterns and comments, option normalisation
 * with clamping and NaN fallback, trigger alignment on the first falling
 * crossing, baseline geometry for unusable samples, bounded canvas mapping for
 * arrays and Float32Array data, the sample cap, and painting through a minimal
 * fake context. No real canvas, browser, LSP server, Telescope picker, network
 * access or telemetry is involved in this gating spec.
 *
 * @module tests.helper.scope-frame
 */
import assert from 'node:assert/strict';

import {
  SCOPE_DEFAULTS,
  assignAnalyserIds,
  paintScope,
  scopeGeometry,
  scopeOptions,
  triggerIndex,
} from '../../runtime-helper/public/scope-frame.mjs';


/**
 * Scope settings returned by the option parser.
 *
 * @typedef {object} ScopeSettings
 * @property {boolean} align - Baseline alignment flag.
 * @property {string} color - Stroke colour.
 * @property {number} thickness - Stroke width.
 * @property {number} scale - Vertical scale.
 * @property {number} pos - Vertical position.
 * @property {number} trigger - Trigger threshold.
 * @property {number} width - Canvas width.
 * @property {number} height - Canvas height.
 */

/**
 * Typed alias for the option parser used with non-object input too.
 *
 * @type {function(unknown=): ScopeSettings}
 */
const readScopeOptions = /** @type {function(unknown=): ScopeSettings} */ (/** @type {unknown} */ (scopeOptions));

/**
 * Typed alias for the scope painter used with a fake canvas context.
 *
 * @type {function(object, object, object=): object}
 */
const paintFrame = /** @type {function(object, object, object=): object} */ (/** @type {unknown} */ (paintScope));

/**
 * Build a minimal canvas context that records drawing calls.
 *
 * Implements only `beginPath`, `moveTo`, `lineTo` and `stroke`, each appending
 * a compact tuple to the shared `calls` array, so painting can be asserted
 * without a real canvas or browser. No drawing side effects escape the fake.
 *
 * @returns {{calls: Array<Array<string|number>>, beginPath: Callable,
 *   moveTo: Callable, lineTo: Callable, stroke: Callable, lineWidth: number,
 *   strokeStyle: string}} Fake context with its call log.
 */
function fakeContext() {
  /** @type {Array<Array<string|number>>} */
  const calls = [];
  return {
    calls,
    beginPath: () => calls.push(['beginPath']),
    moveTo: (x, y) => calls.push(['moveTo', x, y]),
    lineTo: (x, y) => calls.push(['lineTo', x, y]),
    stroke: () => calls.push(['stroke']),
    lineWidth: 1,
    strokeStyle: '#000000',
  };
}

/** Scope id rewriting, option, geometry and painting cases. */
export default [
  {
    name: 'scope-frame assigns a numeric analyser id per method occurrence',
    fn() {
      assert.equal(assignAnalyserIds('note("c4")._scope()'), 'note("c4")._scope(1)');
      const code = [
        'note("c4")._scope()',
        'note("e4")._scope({ color: "red" })',
        'note("g4")._spectrum()',
        'note("b4")._scope(7)',
        'note("d4")._scope({ id: 9, pos: 0.2 })',
      ].join('\n');
      const rewritten = assignAnalyserIds(code).split('\n');
      assert.equal(rewritten[0], 'note("c4")._scope(1)');
      assert.equal(rewritten[1], 'note("e4")._scope(2, { color: "red" })',
        'options-only calls pass a numeric id in the wrapper argument');
      assert.equal(rewritten[2], 'note("g4")._spectrum(1)', 'scope and spectrum count separately');
      assert.equal(rewritten[3], 'note("b4")._scope(7)', 'explicit numeric id is untouched');
      assert.equal(rewritten[4], 'note("d4")._scope(9, { id: 9, pos: 0.2 })',
        'explicit object id becomes the wrapper id');
      assert.equal(assignAnalyserIds('note("c4")._spectrum({ color: "red" })'),
        'note("c4")._spectrum(1, { color: "red" })',
        'spectrum options get the same wrapper id fix');
      assert.equal(assignAnalyserIds('// note("c4")._scope()\n\n-- ._scope()'),
        '// note("c4")._scope()\n\n-- ._scope()', 'comments stay inert');
      assert.equal(assignAnalyserIds('note("_scope()")._scope()'),
        'note("_scope()")._scope(1)', 'quotes do not become method calls');
      const formatted = [
        'note("c4")',
        '  ._scope(',
        '    {',
        '      color: "red",',
        '    },',
        '  )',
      ].join('\n');
      const rewrittenFormatted = assignAnalyserIds(formatted);
      assert.match(rewrittenFormatted, /^note\("c4"\)\s*\._scope\(\s*1,\s*\{/,
        'formatter-style multi-line options calls get a numeric id argument');
      assert.ok(!/\{\s*id\s*:/.test(rewrittenFormatted),
        'the object is no longer used as the wrapper id');
    },
  },
  {
    name: 'scope-frame normalizes settings and bounds invalid values',
    fn() {
      assert.deepEqual(readScopeOptions(), {
        align: true, color: 'white', thickness: 3, scale: 1,
        pos: 0.5, trigger: 0, width: 500, height: 60,
      });
      const options = readScopeOptions({
        align: false, color: '#ff0000', thickness: 1.5, scale: -2,
        pos: 4, trigger: Number.NaN, width: 0, height: -10,
      });
      assert.equal(options.align, false);
      assert.equal(options.color, '#ff0000');
      assert.equal(options.thickness, 1.5);
      assert.equal(options.scale, 0, 'negative scale is clamped');
      assert.equal(options.pos, 1, 'pos is clamped to the canvas');
      assert.equal(options.trigger, SCOPE_DEFAULTS.trigger, 'NaN trigger falls back');
      assert.equal(options.width, 1, 'width is at least one pixel');
      assert.equal(options.height, 1, 'height is at least one pixel');
      assert.equal(readScopeOptions({ color: 42 }).color, 'white', 'non-string colour falls back');
      assert.equal(readScopeOptions(null).pos, SCOPE_DEFAULTS.pos, 'non-table options are safe');
    },
  },
  {
    name: 'scope-frame aligns on the first falling crossing',
    fn() {
      assert.equal(triggerIndex([0.5, -0.5, 0.2], 0, true), 1);
      assert.equal(triggerIndex([0.5, -0.5, 0.2], 0, false), 0, 'alignment can be disabled');
      assert.equal(triggerIndex([0.1, 0.2], 0, true), 0, 'no crossing falls back to zero');
      assert.equal(triggerIndex([], 0, true), 0, 'empty samples fall back to zero');
      assert.equal(triggerIndex([0.5, -0.5], Number.NaN, true), 0, 'invalid trigger is inert');
    },
  },
  {
    name: 'scope-frame renders a baseline when analyser samples are unusable',
    fn() {
      for (const samples of [[], null, 'not-an-array', [1, Number.NaN, 0]]) {
        const geometry = scopeGeometry(samples, { pos: 0.25 });
        assert.equal(geometry.meta.baseline, true, `${String(samples)} is a baseline`);
        assert.equal(geometry.points.length, 2);
        assert.deepEqual(geometry.points, [
          { x: 0, y: 15 }, { x: 500, y: 15 },
        ], 'the line sits at the requested pos, not mid-canvas');
      }
      assert.equal(scopeGeometry([1, 2, 3], { pos: 0.2 }).meta.reason, null,
        'finite samples are not a baseline');
    },
  },
  {
    name: 'scope-frame maps analyser samples to bounded canvas coordinates',
    fn() {
      const geometry = scopeGeometry([0, 0.5, -0.5, 0], {
        width: 400, height: 80, pos: 0.5, scale: 0.5, align: false,
      });
      assert.equal(geometry.meta.baseline, false);
      assert.equal(geometry.meta.samples, 4);
      assert.equal(geometry.meta.segments, 3);
      assert.equal(geometry.points.length, 4);
      assert.equal(geometry.points[0].x, 0);
      assert.equal(geometry.points[1].x, 100, 'x follows width / sample count');
      assert.equal(geometry.points[0].y, 40, 'zero sits on the centre line');
      assert.equal(geometry.points[1].y, 20, 'y follows pos - scale * sample');
      assert.equal(geometry.points[2].y, 60, 'negative samples bend downward');
      assert.ok(geometry.points.every((point) => point.y >= 0 && point.y <= 80),
        'bounded samples stay inside the canvas');
      const aligned = scopeGeometry([0.5, -0.5, 0.5, 0.5], { width: 400, trigger: 0 });
      assert.equal(aligned.meta.start, 1, 'the waveform starts at the trigger crossing');
      assert.equal(aligned.points[0].x, 0, 'the aligned sample becomes x zero');
      assert.ok(aligned.points[aligned.points.length - 1].x > 250,
        'aligned samples still fill the full width without a right-edge gap');
    },
  },
  {
    name: 'scope-frame accepts the Float32Array that the analyser returns',
    fn() {
      const samples = new Float32Array([0, 0.5, -0.5, 0]);
      const geometry = scopeGeometry(samples, { align: false });
      assert.equal(geometry.meta.baseline, false, 'typed analyser data is a real waveform');
      assert.equal(geometry.meta.samples, 4);
      assert.equal(geometry.points.length, 4);
      assert.equal(triggerIndex(samples, 0, true), 2, 'trigger alignment works on typed arrays');
    },
  },
  {
    name: 'scope-frame caps samples so one frame cannot grow without bound',
    fn() {
      const samples = new Array(4096).fill(0);
      const geometry = scopeGeometry(samples);
      assert.equal(geometry.meta.samples, 1024, 'the analyser buffer is capped');
      assert.equal(geometry.points.length, 1024);
      assert.ok(geometry.points.every((point) => Number.isFinite(point.x) && Number.isFinite(point.y)));
    },
  },
  {
    name: 'scope-frame paints colour, thickness and points through a minimal ctx',
    fn() {
      const geometry = scopeGeometry([0, 0.5, 0], { width: 300, height: 60 });
      const ctx = fakeContext();
      const meta = paintFrame(ctx, geometry, { color: '#00ff00', thickness: 5 });
      assert.equal(ctx.lineWidth, 5);
      assert.equal(ctx.strokeStyle, '#00ff00');
      assert.deepEqual(ctx.calls[0], ['beginPath']);
      assert.equal(ctx.calls[1][0], 'moveTo');
      assert.equal(ctx.calls[2][0], 'lineTo');
      assert.deepEqual(ctx.calls.at(-1), ['stroke']);
      assert.equal(ctx.calls.filter((call) => call[0] === 'lineTo').length, geometry.points.length - 1);
      assert.equal(meta, geometry.meta, 'painting reports the frame meta');
    },
  },
];
