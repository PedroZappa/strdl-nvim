import assert from 'node:assert/strict';
import { findCalls, logicalStatements } from '../../runtime-helper/public/logical-source.mjs';

const METHODS = ['_pianoroll', '_punchcard', '_scope', '_spectrum'];
const FORMATTED = [
  'note("c4 e4 g4")',
  '  .gain(0.02)',
  '  ._pianoroll(',
  '    {',
  '      cycles: 2,',
  '      vertical: true,',
  '      id: 1,',
  '    },',
  '  )',
].join('\n');

export default [
  {
    name: 'logical-source keeps a formatted chained call in one statement',
    fn() {
      const statements = logicalStatements(FORMATTED);
      assert.equal(statements.length, 1, 'the chain is a single statement');
      assert.equal(statements[0].text, FORMATTED, 'original line breaks are preserved');
      assert.equal(statements[0].startLine, 0);
      assert.equal(statements[0].endLine, 8);
    },
  },
  {
    name: 'logical-source separates independent statements and skips comments',
    fn() {
      const code = [
        '// a comment',
        'note("c4")._pianoroll()',
        '',
        'note("e4")._pianoroll()',
      ].join('\n');
      const statements = logicalStatements(code);
      assert.equal(statements.length, 2);
      assert.ok(statements[0].text.startsWith('note("c4")'));
      assert.ok(statements[1].text.startsWith('note("e4")'));
      assert.equal(statements[1].startLine, 3);
    },
  },
  {
    name: 'logical-source finds a multi-line graphics call with all its options',
    fn() {
      const calls = findCalls(FORMATTED, METHODS);
      assert.equal(calls.length, 1);
      assert.equal(calls[0].name, '_pianoroll');
      assert.match(calls[0].args, /vertical:\s*true/);
      assert.match(calls[0].args, /cycles:\s*2/);
      assert.ok(calls[0].statement.includes('note("c4 e4 g4")'),
        'the whole chain is available for evaluation');
      assert.ok(calls[0].end > calls[0].start);
    },
  },
  {
    name: 'logical-source finds repeated calls and ignores text in strings/comments',
    fn() {
      const code = [
        'note("._pianoroll()")._pianoroll({ vertical: 1 })._punchcard()',
        '// note("x")._scope()',
        'note("g4")._scope()',
      ].join('\n');
      const calls = findCalls(code, METHODS);
      assert.deepEqual(calls.map((call) => call.name),
        ['_pianoroll', '_punchcard', '_scope']);
      assert.equal(calls[0].args, '{ vertical: 1 }');
      assert.equal(calls[2].args, '');
      assert.ok(calls[2].statement.startsWith('note("g4")'));
    },
  },
  {
    name: 'logical-source handles a call with no closing parenthesis',
    fn() {
      const calls = findCalls('note("c4")._pianoroll({', METHODS);
      assert.equal(calls.length, 0, 'unterminated calls are ignored, not guessed');
    },
  },
];
