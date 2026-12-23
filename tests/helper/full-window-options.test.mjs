/**
 * Deterministic specs for underscoreless full-window visual helpers.
 *
 * Covers method detection, comment/string exclusion, balanced stripping that
 * preserves composition, option extraction and bounded canvas dimensions.
 * Pure Node only: no browser, Neovim or LSP is involved.
 *
 * @module tests.helper.full-window-options
 */
import assert from 'node:assert/strict';
import {
  FULL_WINDOW_HEIGHT,
  FULL_WINDOW_METHODS,
  FULL_WINDOW_WIDTH,
  detectFullWindowMethods,
  extractFullWindowArgs,
  maskNonCode,
  stripFullWindowCalls,
} from '../../runtime-helper/public/full-window-options.mjs';

export default [
  {
    name: 'all nine underscoreless canvas methods are recognized',
    fn() {
      assert.equal(FULL_WINDOW_METHODS.length, 10, 'ten aliases including tscope/fscope');
      for (const name of [
        'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel',
        'scope', 'tscope', 'fscope', 'spectrum', 'animate',
      ]) {
        assert.ok(FULL_WINDOW_METHODS.includes(name), `includes ${name}`);
        assert.deepEqual(detectFullWindowMethods(`note("c4").${name}({ cycles: 2 })`), [name],
          `detects chained .${name}()`);
      }
      assert.deepEqual(detectFullWindowMethods('pianoroll(note("c4"))'), ['pianoroll'],
        'detects global pianoroll()');
      assert.deepEqual(detectFullWindowMethods('pitchwheel(note("c4"))'), ['pitchwheel'],
        'detects global pitchwheel()');
      assert.ok(FULL_WINDOW_WIDTH <= 1024 && FULL_WINDOW_HEIGHT <= 1024
        && FULL_WINDOW_WIDTH > 0 && FULL_WINDOW_HEIGHT > 0,
      'canvas dimensions stay within the 1024px image bound');
    },
  },
  {
    name: 'detection ignores comments, strings and underscore-prefixed widgets',
    fn() {
      const code = [
        '// note("c4").pianoroll()',
        'note("c4")._pianoroll()',
        'const s = "pianoroll()";',
        'note("c4").punchcard()',
      ].join('\n');
      assert.deepEqual(detectFullWindowMethods(code), ['punchcard']);
      const masked = maskNonCode(code);
      assert.equal(masked.length, code.length, 'mask preserves byte offsets');
      assert.equal(masked.split('\n').length, code.split('\n').length,
        'mask preserves newlines');
    },
  },
  {
    name: 'stripping removes calls while preserving composition and line breaks',
    fn() {
      const code = 'stack(\n  note("c4 e4").pianoroll({ cycles: 4 }),\n  note("g4").gain(0.5),\n)';
      const stripped = stripFullWindowCalls(code);
      assert.equal(detectFullWindowMethods(stripped).length, 0, 'no full-window calls remain');
      assert.ok(stripped.includes('note("c4 e4")'), 'first pattern preserved');
      assert.ok(stripped.includes('note("g4").gain(0.5)'), 'second pattern preserved');
      assert.equal(stripped.split('\n').length, code.split('\n').length,
        'line count preserved');
      assert.equal(stripFullWindowCalls('pianoroll(note("c4"))'), '(note("c4"))',
        'global wrapper becomes a parenthesised expression');
      assert.equal(stripFullWindowCalls('note("c4")._pianoroll()'), 'note("c4")._pianoroll()',
        'inline underscore widgets are untouched');
      assert.equal(stripFullWindowCalls(42), 42, 'non-strings are unchanged');
    },
  },
  {
    name: 'option extraction returns the first matching call arguments',
    fn() {
      assert.equal(extractFullWindowArgs('note("c4").pianoroll({ cycles: 2 })', 'pianoroll'),
        '{ cycles: 2 }');
      assert.equal(extractFullWindowArgs('note("c4").animate({ smear: 0.25 })', 'animate'),
        '{ smear: 0.25 }');
      assert.equal(extractFullWindowArgs('note("c4").pianoroll()', 'punchcard'), '');
      assert.equal(extractFullWindowArgs(42, 'pianoroll'), '');
    },
  },
];
