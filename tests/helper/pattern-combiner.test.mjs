/**
 * Gating specs for hidden-page pattern composition.
 *
 * Covers the `stack()` rewrite for unlabelled standalone expressions, the
 * declaration preamble, single-expression pass-through, and the Strudel `$:`
 * / `$name:` labels that must reach the REPL transpiler unchanged. Every input
 * is an in-memory string and the helper is pure: no real browser, visible
 * window, LSP server or network access is involved.
 *
 * @module tests.helper.pattern-combiner
 */
import assert from 'node:assert/strict';
import { combinePatternLines, declarationPreamble } from '../../runtime-helper/public/pattern-combiner.mjs';

export default [
  {
    name: 'pattern-combiner stacks unlabelled standalone expressions',
    fn() {
      const code = 'note("c4")\nnote("e4")';
      assert.equal(
        combinePatternLines(code),
        'stack(\nnote("c4"),\nnote("e4")\n)'
      );
    },
  },
  {
    name: 'pattern-combiner keeps declarations as a preamble',
    fn() {
      const code = 'const x = 1\nnote(x)\nnote("bd")';
      assert.equal(
        combinePatternLines(code),
        'const x = 1\nstack(\nnote(x),\nnote("bd")\n)'
      );
    },
  },
  {
    name: 'pattern-combiner passes a single expression through verbatim',
    fn() {
      const code = 'note("c4 e4 g4")';
      assert.equal(combinePatternLines(code), code);
    },
  },
  {
    name: 'pattern-combiner passes labelled buffers through unchanged',
    fn() {
      const code = [
        'setcpm(30)',
        '',
        '// Drums',
        '$: s("bd sd bd rim, hh*8")',
        '',
        '// Synths "',
      ].join('\n');
      assert.equal(combinePatternLines(code), code);
    },
  },
  {
    name: 'pattern-combiner preserves named labels and declarations',
    fn() {
      const code = [
        'const tone = 0.5',
        '$drums: s("bd sd")',
        '$bass: note("c2").gain(tone)',
      ].join('\n');
      assert.equal(combinePatternLines(code), code);
    },
  },
  {
    name: 'pattern-combiner does not put a label inside stack()',
    fn() {
      const code = 'setcpm(30)\n$: s("bd")';
      const composed = combinePatternLines(code);
      assert.ok(!composed.includes('stack('), 'no stack rewrite for labels');
      assert.ok(composed.includes('$: s("bd")'), 'label stays at statement level');
    },
  },
  {
    name: 'pattern-combiner declaration-preamble keeps imports and exports',
    fn() {
      const code = [
        "import { myPat } from 'https://example.com/pat.mjs'",
        'const k = 2',
        'export const p = myPat',
        'myPat._pianoroll()',
      ].join('\n');
      const preamble = declarationPreamble(code);
      assert.ok(preamble.includes("import { myPat }"), 'import is retained');
      assert.ok(preamble.includes('export const p'), 'export is retained');
      assert.ok(!preamble.includes('_pianoroll'), 'expressions are excluded');
    },
  },
];
