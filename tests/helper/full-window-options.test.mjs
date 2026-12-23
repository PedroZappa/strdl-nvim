/**
 * Deterministic specs for underscoreless full-window visual helpers.
 *
 * Covers method detection, comment/string exclusion, balanced stripping that
 * preserves composition, option extraction, analyser attachment and bounded
 * canvas dimensions.
 * Pure Node only: no browser, Neovim or LSP is involved.
 *
 * @module tests.helper.full-window-options
 */
import assert from 'node:assert/strict';
import {
  FULL_WINDOW_HEIGHT,
  FULL_WINDOW_METHODS,
  FULL_WINDOW_WIDTH,
  attachFullWindowAnalyser,
  detectFullWindowMethods,
  extractFullWindowArgs,
  fullWindowAnalyserSuffix,
  fullWindowCompositeKey,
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
      assert.equal(stripFullWindowCalls('pianoroll(note("c4"))'), 'note("c4")',
        'global wrapper and both parentheses are removed');
      assert.equal(stripFullWindowCalls('pianoroll(note("c4 e4 g4").gain(0.5))'),
        'note("c4 e4 g4").gain(0.5)',
        'global call with chained transforms leaves valid syntax');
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
  {
    name: 'analyser attachment survives stripping of full-window analyser calls',
    fn() {
      for (const method of ['scope', 'tscope', 'fscope', 'spectrum']) {
        const code = `note("c4 e4 g4").${method}()`;
        assert.equal(stripFullWindowCalls(code), 'note("c4 e4 g4")',
          `${method}() is stripped for offscreen painting`);
        assert.equal(fullWindowAnalyserSuffix(code), '.analyze(1)',
          `${method}() still attaches analyser 1 for live samples`);
      }
      assert.equal(fullWindowAnalyserSuffix('note("c4").scope()\nnote("e4").fscope()'),
        '.analyze(1)', 'multiple analyser calls attach only once');
      assert.equal(fullWindowAnalyserSuffix('note("c4")._scope()'), '',
        'inline underscore analyser widgets are not affected');
      assert.equal(fullWindowAnalyserSuffix('// .scope()\nnote("c4")'), '',
        'comments do not attach an analyser');
      assert.equal(fullWindowAnalyserSuffix('note("a.scope()")'), '',
        'strings do not attach an analyser');
      assert.equal(fullWindowAnalyserSuffix('note("c4").pianoroll()'), '',
        'non-analyser methods do not attach an analyser');
      assert.equal(fullWindowAnalyserSuffix(42), '', 'non-strings are safe');
    },
  },
  {
    name: 'analyser attachment stays on the code line past trailing comments',
    fn() {
      const stripped = '// Commands\n\nnote("c4 e4 g4")\n\n// @strdl tags: test\n';
      const attached = attachFullWindowAnalyser(stripped,
        '// Commands\n\nnote("c4 e4 g4").scope()\n\n// @strdl tags: test\n');
      assert.equal(attached, '// Commands\n\nnote("c4 e4 g4").analyze(1)',
        'the suffix attaches to the pattern, not after trailing comments');
      assert.equal(attachFullWindowAnalyser(42, 'note("c4").scope()'), 42,
        'non-string input is unchanged');
      assert.equal(attachFullWindowAnalyser(stripped, stripped), stripped,
        'no suffix is added when the source has no analyser method');
      const blockComment = 'note("c4")\n/* trailing (comment) */\n';
      assert.equal(attachFullWindowAnalyser(blockComment, 'note("c4").scope()\n/* x */'),
        'note("c4").analyze(1)', 'trailing block comments are skipped');
      const declaration = 'note("c4")\nconst opts = { cycles: 2 };\n';
      assert.equal(attachFullWindowAnalyser(declaration, 'note("c4").scope()'), declaration,
        'a trailing declaration is left untouched instead of becoming invalid syntax');
    },
  },
  {
    name: 'multiple full-window methods share one composite background key',
    fn() {
      assert.equal(fullWindowCompositeKey([]), '', 'no methods emit no frame');
      assert.equal(fullWindowCompositeKey(['animate']), '', 'animate uses its own hook');
      assert.equal(fullWindowCompositeKey(['pianoroll', 'animate']), 'pianoroll',
        'a single painter keeps its method-specific key');
      assert.equal(fullWindowCompositeKey(['pianoroll', 'spiral']), 'composite',
        'two painters share one background placement instead of flickering');
      assert.equal(fullWindowCompositeKey(null), '', 'non-array input is safe');
    },
  },
  {
    name: 'full-window stripping ignores parentheses inside strings and comments',
    fn() {
      const withString = 'note("c4").pianoroll({ label: ")" }).gain(0.5)';
      assert.equal(stripFullWindowCalls(withString),
        'note("c4").gain(0.5)', 'closing paren inside a string is ignored');
      assert.equal(extractFullWindowArgs(withString, 'pianoroll'),
        '{ label: ")" }', 'option extraction keeps string parens');
      const withComment = 'note("c4").pianoroll(/* ( */ { cycles: 2 })';
      assert.equal(stripFullWindowCalls(withComment), 'note("c4")',
        'opening paren inside a block comment does not defeat stripping');
      const nested = 'note("c4").pianoroll(pianoroll(note("e4"))).gain(0.5)';
      assert.equal(stripFullWindowCalls(nested), 'note("c4").gain(0.5)',
        'nested global call does not corrupt outer offsets');
    },
  },
];
