/**
 * Deterministic specs for the shared human-facing shell colour helpers.
 *
 * Short `sh -c` child processes probe `scripts/terminal-colors.sh` so FORCE_COLOR
 * and the opt-out variables are tested without depending on the test runner's
 * TTY state. Structural checks cover the scripts that source the helper and the
 * Node tools that import the matching `scripts/wizard-colors.mjs`. No browser,
 * app launch, network, or visible terminal is involved.
 *
 * @module tests.helper.terminal-colors
 */

/**
 * Captured output of a local child-process spawn used by these specs.
 *
 * Only the fields asserted by the tests are declared; the child process itself
 * is a local Node process with no network or visible window.
 *
 * @typedef {object} SpawnResult
 * @property {number|null} status - Exit status reported by `spawnSync`.
 * @property {string} stdout - Captured standard output.
 * @property {string} stderr - Captured standard error.
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const HELPER = join(ROOT, 'scripts', 'terminal-colors.sh');
const SHELL_SCRIPTS = [
  'scripts/dev-session.sh',
  'scripts/local-dev.sh',
  'scripts/nvim-dev.sh',
  'scripts/sidebar-session.sh',
  'scripts/visual-session.sh',
  'tests/integration/abi_check.sh',
  'tests/integration/real_headless_engine.sh',
  'tests/integration/real_lsp.sh',
  'tests/integration/real_native_img.sh',
  'tests/integration/real_telescope.sh',
];
const NODE_TOOLS = ['scripts/check-doc-comments.mjs', 'scripts/build-reference.mjs'];

/**
 * Source the shared helper in a child shell and run one command.
 *
 * Colour environment is cleared unless overridden so an inherited `NO_COLOR`
 * from the test caller cannot make the assertions ambiguous.
 *
 * @param {Record<string, string>} env - Environment overrides for the child.
 * @param {string} command - Shell command to run after sourcing the helper.
 * @returns {SpawnResult} Spawn result with captured stdout and status.
 */
function probe(env, command) {
  return spawnSync('sh', ['-c', `. "$1"; ${command}`, 'sh', HELPER], {
    env: {
      ...process.env,
      FORCE_COLOR: '',
      NO_COLOR: '',
      STRDL_NO_COLOR: '',
      ...env,
    },
    encoding: 'utf8',
  });
}

export default [
  {
    name: 'shell colors emit ANSI when forced',
    fn() {
      const result = probe({ FORCE_COLOR: '1' }, 'printf "%s|%s\\n" "$STRDL_RED" "$STRDL_RESET"');
      assert.equal(result.status, 0, 'helper sources cleanly');
      assert.equal(result.stdout, '\u001b[31m|\u001b[0m\n', 'red and reset codes are emitted');
    },
  },
  {
    name: 'shell colors respect NO_COLOR and STRDL_NO_COLOR',
    fn() {
      for (const key of ['NO_COLOR', 'STRDL_NO_COLOR']) {
        const result = probe({ FORCE_COLOR: '1', [key]: '1' }, 'printf "%s|%s\\n" "$STRDL_RED" "$STRDL_RESET"');
        assert.equal(result.status, 0, `${key} helper sources cleanly`);
        assert.equal(result.stdout, '|\n', `${key} suppresses ANSI`);
      }
    },
  },
  {
    name: 'shell report colors result labels only',
    fn() {
      const input = "printf '%s\\n' 'PASS: ok' 'FAIL: bad' 'SKIP: env' 'INFO: hi' 'plain' | strdl_color_report";
      const result = probe({ FORCE_COLOR: '1' }, input);
      assert.equal(result.status, 0, 'report helper runs');
      assert.equal(result.stdout, [
        '\u001b[32mPASS\u001b[0m: ok',
        '\u001b[31mFAIL\u001b[0m: bad',
        '\u001b[33mSKIP\u001b[0m: env',
        '\u001b[36mINFO\u001b[0m: hi',
        'plain',
        '',
      ].join('\n'), 'only known labels are coloured');
    },
  },
  {
    name: 'human-facing shell scripts source the shared helper',
    fn() {
      for (const file of SHELL_SCRIPTS) {
        const source = readFileSync(join(ROOT, file), 'utf8');
        assert.ok(source.includes('terminal-colors.sh'), `${file} sources shared colours`);
        assert.ok(/STRDL_(RED|GREEN|YELLOW|CYAN|BOLD)/.test(source), `${file} paints human output`);
      }
    },
  },
  {
    name: 'remaining Node tools use the shared colour helpers',
    fn() {
      for (const file of NODE_TOOLS) {
        const source = readFileSync(join(ROOT, file), 'utf8');
        assert.ok(source.includes("from './wizard-colors.mjs'"), `${file} imports shared colours`);
      }
    },
  },
];
