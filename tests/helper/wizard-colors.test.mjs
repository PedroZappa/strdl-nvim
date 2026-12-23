/**
 * Deterministic specs for the shared interactive-wizard colour helpers.
 *
 * Uses short Node child processes so FORCE_COLOR and NO_COLOR can be tested
 * without relying on the test runner's TTY state. Also asserts that every
 * opt-in wizard imports the shared helpers instead of defining private ANSI
 * codes. No browser, app launch, network or visible terminal is involved.
 *
 * @module tests.helper.wizard-colors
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
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const HELPER = join(ROOT, 'scripts', 'wizard-colors.mjs');
// ESM import specifiers are URLs. A bare Windows path such as `D:\repo\file.mjs`
// would be parsed as scheme `d:` and fail to load in the child process.
const HELPER_URL = JSON.stringify(pathToFileURL(HELPER).href);
const WIZARDS = [
  'sidebar-manual.mjs',
  'external-io-manual.mjs',
  'visual-matrix.mjs',
  'pianoroll-parity.mjs',
  'punchcard-parity.mjs',
  'scope-parity.mjs',
  'spectrum-parity.mjs',
  'spiral-parity.mjs',
  'pitchwheel-parity.mjs',
  'extmarks-wizard.mjs',
  'multi-call-wizard.mjs',
  'completion-wizard.mjs',
  'full-window-wizard.mjs',
];

/**
 * Run a tiny module that paints text with the shared helper.
 *
 * @param {Record<string, string>} env - Environment overrides for the child.
 * @returns {SpawnResult} Spawn result with captured stdout and status.
 */
function paintInChild(env) {
  const script = `import { bold, paint } from ${HELPER_URL};`
    + " process.stdout.write(bold('HEAD') + '|' + paint('nope', 'PLAIN'));";
  return spawnSync(process.execPath, ['--input-type=module', '-e', script], {
    env: { ...process.env, ...env },
    encoding: 'utf8',
  });
}

/**
 * Render the structural colours and both verdict legends in a child module.
 *
 * Colour environment is cleared unless overridden so an inherited `NO_COLOR`
 * from the test caller cannot make the assertions ambiguous.
 *
 * @param {Record<string, string>} env - Environment overrides for the child.
 * @returns {SpawnResult} Spawn result with captured stdout and status.
 */
function legendInChild(env) {
  const script = `import { blue, magenta, verdict_keys, verdict_prompt } from ${HELPER_URL};`
    + " process.stdout.write(blue('HEAD') + '|' + magenta('NOTE') + '|'"
    + " + verdict_prompt() + '|' + verdict_keys());";
  return spawnSync(process.execPath, ['--input-type=module', '-e', script], {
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
    name: 'wizard colors emit ANSI when forced',
    fn() {
      const result = paintInChild({ FORCE_COLOR: '1', NO_COLOR: '', STRDL_NO_COLOR: '' });
      assert.equal(result.status, 0, 'child module loads');
      assert.match(result.stdout, /\u001b\[1mHEAD\u001b\[0m/, 'bold text is wrapped');
      assert.ok(result.stdout.includes('|PLAIN'), 'unknown style stays plain');
    },
  },
  {
    name: 'wizard colors respect NO_COLOR and STRDL_NO_COLOR',
    fn() {
      for (const key of ['NO_COLOR', 'STRDL_NO_COLOR']) {
        const result = paintInChild({ FORCE_COLOR: '1', NO_COLOR: '', STRDL_NO_COLOR: '', [key]: '1' });
        assert.equal(result.status, 0, `${key} child module loads`);
        assert.equal(result.stdout, 'HEAD|PLAIN', `${key} suppresses ANSI`);
      }
    },
  },
  {
    name: 'verdict legend colours each key when forced',
    fn() {
      const result = legendInChild({ FORCE_COLOR: '1' });
      assert.equal(result.status, 0, 'child module loads');
      assert.ok(result.stdout.includes('\u001b[34mHEAD\u001b[0m'), 'structure is blue');
      assert.ok(result.stdout.includes('\u001b[35mNOTE\u001b[0m'), 'notes are magenta');
      for (const [code, key] of [[32, '[p]'], [31, '[f]'], [33, '[s]'], [35, '[n]'], [36, '[r]'], [2, '[q]']]) {
        assert.ok(result.stdout.includes(`\u001b[${code}m${key}\u001b[0m`), `${key} uses its outcome colour`);
      }
    },
  },
  {
    name: 'verdict legend stays byte-identical when colour is off',
    fn() {
      const result = legendInChild({ NO_COLOR: '1' });
      assert.equal(result.status, 0, 'child module loads');
      assert.equal(result.stdout, 'HEAD|NOTE|  [p]ass/[f]ail/[s]kip/[n]ote/[r]elaunch/[q]uit: '
        + '|  Enter p, f, s, n, r, or q.\n', 'plain legend keeps the original wording');
    },
  },
  {
    name: 'every opt-in wizard uses the shared colour helpers',
    fn() {
      for (const file of WIZARDS) {
        const source = readFileSync(join(ROOT, 'scripts', file), 'utf8');
        assert.ok(source.includes("from './wizard-colors.mjs'"), `${file} imports shared colours`);
        assert.ok(/bold\(|cyan\(|dim\(|green\(|red\(|yellow\(/.test(source), `${file} paints output`);
        assert.ok(source.includes('blue('), `${file} paints structure in blue`);
        assert.ok(source.includes('magenta('), `${file} paints notes in magenta`);
        assert.ok(source.includes('verdict_prompt()'), `${file} uses the shared verdict prompt`);
        assert.ok(source.includes('verdict_keys()'), `${file} uses the shared key hint`);
      }
    },
  },
];
