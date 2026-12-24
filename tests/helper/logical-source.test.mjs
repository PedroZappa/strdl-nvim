/**
 * Gating specs for logical statement and graphics-call scanning.
 *
 * Covers multi-line chained statements, comment skipping, repeated and
 * string-embedded calls, truncation after a graphics call, and unterminated
 * calls. Every input is an in-memory string and both helpers are pure: no real
 * browser, visible window, LSP server or network access is involved.
 *
 * @module tests.helper.logical-source
 */
import assert from 'node:assert/strict';
import { argumentOfCall, findCalls, logicalStatements } from '../../runtime-helper/public/logical-source.mjs';

/**
 * Graphics method names passed to `findCalls()` by these specs.
 */
const METHODS = ['_pianoroll', '_punchcard', '_spiral', '_scope', '_spectrum'];

/**
 * Multi-line chained pattern used to exercise logical statement boundaries.
 */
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
    name: 'logical-source lets capture truncate after the graphics call',
    fn() {
      const code = 'note("c4 e4")._pianoroll({ fill: 1 }).color("red")';
      const calls = findCalls(code, METHODS);
      assert.equal(calls.length, 1);
      const call = calls[0];
      const upToCall = call.statement.slice(0, call.end - call.statementStart);
      assert.equal(upToCall, 'note("c4 e4")._pianoroll({ fill: 1 })',
        'trailing transformations are excluded from the captured pattern');
      assert.ok(code.slice(call.end).includes('.color("red")'),
        'the full statement still carries the transformation for playback');
    },
  },
  {
    name: 'logical-source handles a call with no closing parenthesis',
    fn() {
      const calls = findCalls('note("c4")._pianoroll({', METHODS);
      assert.equal(calls.length, 0, 'unterminated calls are ignored, not guessed');
    },
  },
  {
    name: 'logical-source skips template literals containing quotes',
    fn() {
      const code = "note(`it's c4`)._pianoroll()";
      const statements = logicalStatements(code);
      assert.equal(statements.length, 1);
      assert.deepEqual(findCalls(code, METHODS).map((call) => call.name),
        ['_pianoroll'], 'widget call after a template literal is found');
    },
  },
  {
    name: 'logical-source ignores block comments and their brackets',
    fn() {
      const code = '/* ( */\n/* s("bd")._pianoroll() */\nnote("c4")._scope()';
      const statements = logicalStatements(code);
      assert.equal(statements.length, 1, 'comment-only lines are skipped');
      assert.equal(statements[0].startLine, 2);
      assert.deepEqual(findCalls(code, METHODS).map((call) => call.name),
        ['_scope'], 'commented widget calls are ignored');
    },
  },
  {
    name: 'logical-source keeps a method chain across a comment line',
    fn() {
      const code = 'note("c4 e4")\n  // leading comment\n  ._pianoroll()';
      const statements = logicalStatements(code);
      assert.equal(statements.length, 1, 'comment does not split the chain');
      const calls = findCalls(code, METHODS);
      assert.equal(calls.length, 1);
      assert.ok(calls[0].statement.startsWith('note("c4 e4")'),
        'statement includes the receiver before the graphics call');
    },
  },
  {
    name: 'logical-source treats a multiline template as one statement',
    fn() {
      const code = 'const x = `c4 e4\n g4 b4`;\ns("bd")';
      const statements = logicalStatements(code);
      assert.equal(statements.length, 2);
      assert.equal(statements[0].endLine, 1, 'template literal stays one statement');
    },
  },
  {
    name: 'argumentOfCall isolates one widget argument inside a stack',
    fn() {
      const code = [
        'stack(note("c4 e4").gain(0.02)._pianoroll(),',
        '  note("g4 b4").gain(0.02)._punchcard(),',
        '  note("e4 g4").gain(0.02)._spiral())',
      ].join('\n');
      const calls = findCalls(code, METHODS);
      assert.equal(calls.length, 3);
      const punchcard = calls.find((call) => call.name === '_punchcard');
      assert.ok(punchcard);
      assert.equal(argumentOfCall(code, punchcard),
        'note("g4 b4").gain(0.02)._punchcard()',
        'punchcard captures only its own stack argument');
      const chained = 'note("c4 e4").gain(0.02)._punchcard().gain(0.5)';
      const chainCall = findCalls(chained, METHODS)[0];
      assert.equal(argumentOfCall(chained, chainCall), chained,
        'later transformations on the same argument are kept');
    },
  },
];
