import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { buildSourceOffsetMap } from '../../runtime-helper/public/source-offset-map.mjs';

const fixture = readFileSync(
  new URL('../../tests/fixtures/inline/multiple.strudel', import.meta.url), 'utf8',
);
const stackedProgram = 'stack(\nnote("c4 e4"),\nnote("g4 b4")\n)';
const stackedFixture = [
  'stack(',
  'note("c4 f3 c3 d3")._pianoroll(),',
  's("bd sd hh hh")._punchcard(),',
  'note("a4 a3 e4 d3 e3")._pianoroll(),',
  'note("d3 d1 e2 f3")._pianoroll()',
  ')',
].join('\n');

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
];
