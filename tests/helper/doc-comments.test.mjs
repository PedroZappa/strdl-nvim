/**
 * Deterministic specs for typed Lua annotation enforcement.
 *
 * Calls the documentation checker's pure source-level entry point with inline
 * fixtures, so no Neovim, filesystem fixture or network is involved. The cases
 * are failures-first: each bad fixture is accepted by the structural-only
 * check and rejected by the typed check, proving that the new rules, not the
 * pre-existing presence check, produce the failure.
 *
 * @module tests.helper.doc-comments
 */
import assert from 'node:assert/strict';
import { checkLuaSource, expectedModule } from '../../scripts/check-doc-comments.mjs';

/** Repository-relative path used for every typed fixture in this suite. */
const TYPED_PATH = 'lua/strdl/example.lua';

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
    name: 'module names drop a trailing init segment',
    async fn() {
      assert.equal(expectedModule('lua/strdl/init.lua'), 'strdl');
      assert.equal(expectedModule('lua/strdl/runtime/init.lua'), 'strdl.runtime');
      assert.equal(expectedModule('lua/strdl/events.lua'), 'strdl.events');
    },
  },
];
