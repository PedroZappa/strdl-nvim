/**
 * Gating specs for whole-buffer pattern combination.
 *
 * Verifies that generated code is syntactically valid JavaScript and that
 * `$:` / named label statements are unwrapped into stackable expression bodies,
 * matching the vendored `@strudel/web@1.3.0` runtime where the label `.p()`
 * method is unavailable on the global Pattern class. Pure in-memory strings
 * only; no browser or engine needed.
 *
 * @module tests.helper.combine-patterns
 */
import assert from 'node:assert/strict';
import { Script } from 'node:vm';
import { combinePatternLines, declarationPreamble } from '../../runtime-helper/public/combine-patterns.mjs';

/**
 * Verify that combined code parses as a JavaScript script.
 *
 * @param {string} code - Generated source to parse.
 * @returns {void}
 */
function assertParses(code) {
  assert.doesNotThrow(() => new Script(code), 'generated code is valid JavaScript');
}

export default [
  {
    name: 'combine-patterns unwraps multiple $: labels into a stack',
    fn() {
      const code = [
        '$: s("bd*2")',
        '.gain(0.5)',
        '',
        '$: note("<c4 e4>")',
      ].join('\n');
      const out = combinePatternLines(code);
      assertParses(out);
      assert.equal((out.match(/\$: /g) || []).length, 0, 'labels are removed');
      assert.ok(out.startsWith('stack(\n'), 'labeled bodies are stacked');
      assert.ok(out.includes('s("bd*2")\n.gain(0.5)'), 'chained label body stays intact');
      assert.ok(out.includes('note("<c4 e4>")'), 'second label body is included');
    },
  },
  {
    name: 'combine-patterns handles the shipped layered dub snippet',
    fn() {
      const code = [
        '// @strdl title: Layered dub tune',
        '$: note("[~ [<[d3,a3,f4]!2]>]*2")',
        '.sound("gm_electric_guitar_muted").delay(.5)',
        '$: sound("bd rim").bank("RolandTR707").delay(.5)',
        '$: n("<4 3>").scale("D4:minor").gain(.4)',
      ].join('\n');
      const out = combinePatternLines(code);
      assertParses(out);
      assert.equal((out.match(/\$: /g) || []).length, 0, 'no label reaches the transpiler');
      assert.ok(!out.includes('stack(\n$:'), 'labels are never placed inside stack()');
      assert.equal((out.match(/^\$[^\n]*|sound\("bd rim"\)|n\("<4 3>"\)/gm) || []).length, 2,
        'named pattern bodies are retained');
    },
  },
  {
    name: 'combine-patterns stacks labeled and unlabeled expressions after declarations',
    fn() {
      const code = [
        'const p = s("bd")',
        '$: p',
        's("hh*2")',
        'note("c4")',
      ].join('\n');
      const out = combinePatternLines(code);
      assertParses(out);
      assert.ok(out.startsWith('const p = s("bd")\nstack(\n'), 'preamble stays top-level');
      assert.ok(out.includes('p,\ns("hh*2"),\nnote("c4")'), 'all expression bodies are stacked');
    },
  },
  {
    name: 'declaration-preamble keeps imports and exports for widget capture',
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
  {
    name: 'combine-patterns returns the original source for a single expression',
    fn() {
      const code = 'const p = s("bd")\np._pianoroll()';
      assert.equal(combinePatternLines(code), code, 'single expression needs no stack');
      assertParses(combinePatternLines(code));
    },
  },
  {
    name: 'combine-patterns unwraps a single labeled pattern',
    fn() {
      assert.equal(combinePatternLines('$: s("bd*4")'), 's("bd*4")',
        'single label is removed while the expression stays intact');
      assertParses(combinePatternLines('$: s("bd*4")'));
    },
  },
];
