/**
 * Deterministic tests for `_animate` smear parsing and marker stripping.
 *
 * Covers the exported default and canvas-size constants, bounded `parseSmear`
 * parsing of inline and multi-line option calls, and `stripAnimateCalls`
 * removal of the plugin-only marker while leaving other Strudel graphics calls
 * untouched. These are gating specs: pure local string processing with no real
 * browser, visible window, LSP server or network access.
 *
 * @module tests.helper.animate-options
 */
import assert from 'node:assert/strict';

import {
  ANIMATE_HEIGHT,
  ANIMATE_WIDTH,
  DEFAULT_SMEAR,
  parseSmear,
  stripAnimateCalls,
} from '../../runtime-helper/public/animate-options.mjs';

export default [
  {
    name: 'animate option defaults and canvas size mirror the hidden widget',
    fn() {
      assert.equal(DEFAULT_SMEAR, 0.5);
      assert.equal(ANIMATE_WIDTH, 500);
      assert.equal(ANIMATE_HEIGHT, 60);
      assert.equal(parseSmear(), DEFAULT_SMEAR, 'missing code uses the upstream default');
      assert.equal(parseSmear('note("c4")'), DEFAULT_SMEAR, 'no marker uses the default');
      assert.equal(parseSmear('_animate()'), DEFAULT_SMEAR, 'an empty call uses the default');
      assert.equal(parseSmear('_animate({ smear: 0.25 })'), 0.25);
    },
  },
  {
    name: 'animate smear is bounded and survives formatted option calls',
    fn() {
      assert.equal(parseSmear('_animate({ smear: 0 })'), 0);
      assert.equal(parseSmear('_animate({ smear: 1 })'), 1);
      assert.equal(parseSmear('_animate({ smear: -0.5 })'), 0, 'negative smear is clamped');
      assert.equal(parseSmear('_animate({ smear: 2 })'), 1, 'oversized smear is clamped');
      assert.equal(parseSmear('_animate({ smear: "x" })'), DEFAULT_SMEAR,
        'a non-numeric value falls back');
      assert.equal(parseSmear('_animate({ smear: 0.5, other: 1 })'), 0.5);
      const formatted = [
        'note("c4")',
        '  ._animate({',
        '    smear: 0.75,',
        '  })',
      ].join('\n');
      assert.equal(parseSmear(formatted), 0.75, 'multi-line options are parsed');
    },
  },
  {
    name: 'animate marker stripping keeps the Strudel code evaluable',
    fn() {
      const chained = 'note("c4 e4")._animate({ smear: 0.5 })';
      assert.equal(stripAnimateCalls(chained), 'note("c4 e4")');
      assert.equal(stripAnimateCalls('_animate()'), '', 'a bare marker is removed');
      assert.equal(stripAnimateCalls('_animate({ smear: 0.5 });'), '', 'and its semicolon');
      const formatted = 'note("c4 e4")\n  .gain(0.02)\n  ._animate({ smear: 0.5 })';
      assert.equal(stripAnimateCalls(formatted), 'note("c4 e4")\n  .gain(0.02)\n  ');
      assert.equal(stripAnimateCalls('note("c4")._pianoroll()'), 'note("c4")._pianoroll()',
        'other graphics calls are untouched');
      assert.equal(stripAnimateCalls(undefined), undefined, 'non-string input is returned');
    },
  },
];
