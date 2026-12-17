/**
 * Deterministic specs for typed Lua annotation enforcement.
 *
 * Calls the documentation checker's pure source-level entry point with inline
 * fixtures, so no Neovim, filesystem fixture or network is involved. The cases
 * are failures-first: each bad fixture is accepted by the structural-only
 * check and rejected by the typed check, proving that the new rules, not the
 * pre-existing presence check, produce the failure. The JSDoc cases cover
 * type tokens, `@returns`, `@param` presence and `@module` agreement.
 *
 * @module tests.helper.doc-comments
 */
import assert from 'node:assert/strict';
import { checkJsSource, checkLuaSource, expectedModule } from '../../scripts/check-doc-comments.mjs';

/** Repository-relative path used for every typed fixture in this suite. */
const TYPED_PATH = 'lua/strdl/example.lua';

/** A JSDoc module with one documented parameter used as a baseline. */
const VALID_JS_SOURCE = `/** Example JS module.
 * @module tests/example
 */

/**
 * Echo a message.
 * @param {string} message - Message to echo.
 * @returns {string} The same message.
 */
${'export function echo(message) {'}
  return message;
}
`;

/** A correctly typed Lua module used as the baseline for negative cases. */
const VALID_SOURCE = `--- Example module for annotation checks.
---@module 'strdl.example'

--- Echo a message back to the caller.
---@param message string Message to echo.
---@return string The same message.
${'function M.echo(message)'}
  return message
end
`;

export default [
  {
    name: 'typed annotation checker accepts a fully annotated function',
    async fn() {
      assert.deepEqual(checkLuaSource(VALID_SOURCE, TYPED_PATH, true), []);
    },
  },
  {
    name: 'typed annotation checker rejects a legacy two-dash tag',
    async fn() {
      const source = VALID_SOURCE.replace('---@param message string', '-- @param message string');
      const problems = checkLuaSource(source, TYPED_PATH, true);
      assert.ok(problems.some((problem) => problem.includes("legacy '-- @' prefix")));
      assert.deepEqual(checkLuaSource(source, TYPED_PATH, false), []);
    },
  },
  {
    name: 'typed annotation checker rejects a misnamed parameter',
    async fn() {
      const source = VALID_SOURCE.replace('---@param message string', '---@param wrong string');
      const problems = checkLuaSource(source, TYPED_PATH, true);
      assert.ok(problems.some((problem) => problem.includes('do not match signature')));
      assert.deepEqual(checkLuaSource(source, TYPED_PATH, false), []);
    },
  },
  {
    name: 'typed annotation checker rejects an unsupported type token',
    async fn() {
      const source = VALID_SOURCE.replace('---@param message string', '---@param message widget');
      const problems = checkLuaSource(source, TYPED_PATH, true);
      assert.ok(problems.some((problem) => problem.includes("unsupported type 'widget'")));
      assert.deepEqual(checkLuaSource(source, TYPED_PATH, false), []);
    },
  },
  {
    name: 'typed annotation checker rejects a missing return tag',
    async fn() {
      const source = VALID_SOURCE.replace('---@return string The same message.\n', '');
      const problems = checkLuaSource(source, TYPED_PATH, true);
      assert.ok(problems.some((problem) => problem.includes('missing @return tag')));
      assert.deepEqual(checkLuaSource(source, TYPED_PATH, false), []);
    },
  },
  {
    name: 'typed annotation checker rejects a module name that does not match the path',
    async fn() {
      const source = VALID_SOURCE.replace("---@module 'strdl.example'", "---@module 'strdl.other'");
      const problems = checkLuaSource(source, TYPED_PATH, true);
      assert.ok(problems.some((problem) => problem.includes('does not match strdl.example')));
      assert.deepEqual(checkLuaSource(source, TYPED_PATH, false), []);
    },
  },
  {
    name: 'structural check still rejects a function without a doc block',
    async fn() {
      const source = VALID_SOURCE.replace(
        '--- Echo a message back to the caller.\n---@param message string Message to echo.\n---@return string The same message.\n',
        '',
      );
      const problems = checkLuaSource(source, TYPED_PATH, false);
      assert.ok(problems.some((problem) => problem.includes('missing doc block')));
    },
  },
  {
    name: 'JSDoc checker accepts matching parameter names',
    async fn() {
      assert.deepEqual(checkJsSource(VALID_JS_SOURCE, true), []);
    },
  },
  {
    name: 'JSDoc checker rejects a parameter name absent from the signature',
    async fn() {
      const source = VALID_JS_SOURCE.replace('@param {string} message', '@param {string} wrong');
      const problems = checkJsSource(source, true);
      assert.ok(problems.some((problem) => problem.includes('do not match signature')));
      assert.deepEqual(checkJsSource(source, false), []);
    },
  },
  {
    name: 'JSDoc checker rejects an unsupported type token',
    async fn() {
      const source = VALID_JS_SOURCE.replace('@param {string} message', '@param {widget} message');
      const problems = checkJsSource(source, true);
      assert.ok(problems.some((problem) => problem.includes("unsupported JSDoc type 'widget'")));
      assert.deepEqual(checkJsSource(source, false), []);
    },
  },
  {
    name: 'JSDoc checker rejects a missing @returns tag',
    async fn() {
      const source = VALID_JS_SOURCE.replace(' * @returns {string} The same message.\n', '');
      const problems = checkJsSource(source, true);
      assert.ok(problems.some((problem) => problem.includes('missing @returns tag')));
      assert.deepEqual(checkJsSource(source, false), []);
    },
  },
  {
    name: 'JSDoc checker rejects a function without parameter tags',
    async fn() {
      const source = VALID_JS_SOURCE.replace(' * @param {string} message - Message to echo.\n', '');
      const problems = checkJsSource(source, true);
      assert.ok(problems.some((problem) => problem.includes('missing @param tags')));
      assert.deepEqual(checkJsSource(source, false), []);
    },
  },
  {
    name: 'JSDoc checker accepts a module name matching the file path',
    async fn() {
      assert.deepEqual(checkJsSource(VALID_JS_SOURCE, true, 'tests/example.mjs'), []);
    },
  },
  {
    name: 'JSDoc checker rejects a module name that disagrees with the path',
    async fn() {
      const problems = checkJsSource(VALID_JS_SOURCE, true, 'tests/other.mjs');
      assert.ok(problems.some((problem) => problem.includes('does not match tests/other')));
    },
  },
  {
    name: 'JSDoc checker does not treat class constructor tags as function parameters',
    async fn() {
      const source = VALID_JS_SOURCE
        .replace('@param {string} message - Message to echo.', '@param {string} code - Error code.')
        .replace('export function echo(message) {', 'export class Example {');
      assert.deepEqual(checkJsSource(source, true), []);
    },
  },
  {
    name: 'module names drop a trailing init segment',
    async fn() {
      assert.equal(expectedModule('lua/strdl/init.lua'), 'strdl');
      assert.equal(expectedModule('lua/strdl/runtime/init.lua'), 'strdl.runtime');
      assert.equal(expectedModule('lua/strdl/events.lua'), 'strdl.events');
    },
  },
];
