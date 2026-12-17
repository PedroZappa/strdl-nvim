/**
 * Deterministic gating specs for source-offset translation of rewritten code.
 *
 * Exercises `buildSourceOffsetMap()` so offsets produced by Strudel's
 * multi-line `stack(...)` rewriting land back on the original buffer text,
 * including clamped, non-finite and commented-fixture inputs. All inputs are
 * local strings and checked-in fixtures: no real browser, LSP server, network
 * or live evaluation is involved.
 *
 * @module tests.helper.source-offset-map
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { buildSourceOffsetMap } from '../../runtime-helper/public/source-offset-map.mjs';

/**
 * Checked-in commented Strudel fixture used as the original buffer text.
 *
 * Loaded from disk so offset translation is checked against a realistic,
 * multi-line source rather than a hand-written approximation.
 */
const fixture = readFileSync(
  new URL('../../tests/fixtures/inline/multiple.strudel', import.meta.url), 'utf8',
);
/**
 * Minimal rewritten program used to exercise two-line stack translation.
 *
 * Mirrors the shape produced by the helper's inline-stack rewrite so token
 * offsets can be compared directly with the unrewritten source.
 */
const stackedProgram = 'stack(\nnote("c4 e4"),\nnote("g4 b4")\n)';
/**
 * Rewritten form of `fixture` with graphics methods inserted per line.
 *
 * Provides synthetic characters around the original tokens so mapping must
 * skip comments and rewritten decoration while preserving token boundaries.
 */
const stackedFixture = [
  'stack(',
  'note("c4 f3 c3 d3")._pianoroll(),',
  's("bd sd hh hh")._punchcard(),',
  'note("a4 a3 e4 d3 e3")._pianoroll(),',
  'note("d3 d1 e2 f3")._pianoroll()',
  ')',
].join('\n');
/**
 * Checked-in example whose chained declarations are indented on continuation
 * lines. Its source text is not rewritten by the helper, so translation must be
 * an exact identity for every token, including those after a leading indent.
 */
const demoFixture = readFileSync(
  new URL('../../examples/visual-demo.strudel', import.meta.url), 'utf8',
);

export default [
  {
    name: 'source offset map is identity when the code is not rewritten',
    fn() {
      const code = 'note("c4 e4")';
      const toSource = buildSourceOffsetMap(code, code);
      assert.equal(toSource(0), 0);
      assert.equal(toSource(6), code.indexOf('c4'));
      assert.equal(toSource(code.indexOf('e4')), code.indexOf('e4'));
      assert.ok(toSource(code.length + 4) <= code.length, 'offsets past the source are clamped');
      assert.equal(toSource(NaN), 0, 'non-finite offsets become zero');
    },
  },
  {
    name: 'source offset map translates a two-line stack program to buffer offsets',
    fn() {
      const code = 'note("c4 e4")\nnote("g4 b4")';
      const toSource = buildSourceOffsetMap(code, stackedProgram);
      assert.equal(toSource(stackedProgram.indexOf('c4')), code.indexOf('c4'));
      assert.equal(toSource(stackedProgram.indexOf('e4')), code.indexOf('e4'));
      assert.equal(toSource(stackedProgram.indexOf('g4')), code.indexOf('g4'));
      assert.equal(toSource(stackedProgram.indexOf('b4')), code.indexOf('b4'));
    },
  },
  {
    name: 'source offset map maps identical source lines to their own occurrence',
    fn() {
      const line = 'note("c4 e4 g4").s("saw")._pianoroll()';
      const code = ['s("sine")', line, line].join('\n');
      const stacked = ['stack(', 's("sine"),', line + ',', line, ')'].join('\n');
      const toSource = buildSourceOffsetMap(code, stacked);
      const first = code.indexOf(line);
      const second = code.indexOf(line, first + 1);
      const stackedFirst = stacked.indexOf(line);
      const stackedSecond = stacked.indexOf(line, stackedFirst + 1);
      assert.ok(toSource(stackedFirst) >= first && toSource(stackedFirst) < first + line.length,
        'the first identical line maps to the first source line');
      assert.ok(toSource(stackedSecond) >= second && toSource(stackedSecond) < second + line.length,
        'the second identical line maps to the second source line');
      const token = stacked.indexOf('g4', stackedSecond);
      const mapped = toSource(token);
      assert.equal(code.slice(mapped, mapped + 2), 'g4', 'the second line token resolves on its own row');
    },
  },
  {
    name: 'source offset map keeps commented multi-line fixtures on their code lines',
    fn() {
      const toSource = buildSourceOffsetMap(fixture, stackedFixture);
      for (const token of ['c4 f3', 'bd sd', 'a4 a3', 'd3 d1']) {
        const mapped = toSource(stackedFixture.indexOf(token));
        assert.equal(fixture.slice(mapped, mapped + token.length), token,
          `${token} maps onto the original code, not a comment`);
      }
      const start = toSource(stackedFixture.indexOf('c4 f3'));
      const stop = toSource(stackedFixture.indexOf('c4 f3') + 2);
      assert.equal(fixture.slice(start, stop), 'c4', 'token end maps to the token end');
      const synthetic = toSource(0);
      assert.ok(Number.isFinite(synthetic) && synthetic >= 0 && synthetic <= fixture.length,
        'synthetic stack characters map to a bounded source offset');
    },
  },
  {
    name: 'source offset map keeps indented chained lines on their own tokens',
    fn() {
      const toSource = buildSourceOffsetMap(demoFixture, demoFixture);
      for (const token of ['<0 2 1 3 2>', 'saw', 'cyan', 'magenta', 'bd', '_pianoroll']) {
        const at = demoFixture.indexOf(token);
        assert.equal(toSource(at), at,
          `${token} on an indented chained line maps to its own offset`);
        assert.equal(demoFixture.slice(toSource(at), toSource(at) + token.length), token,
          `${token} is still the source text after translation`);
      }
      const saw = demoFixture.indexOf('saw');
      assert.notEqual(toSource(saw), demoFixture.indexOf(')'),
        'a chained token does not collapse to the end of the preceding line');
    },
  },
];
