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
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const HELPER = join(ROOT, 'scripts', 'wizard-colors.mjs');
const WIZARDS = [
  'sidebar-manual.mjs',
  'visual-matrix.mjs',
  'pianoroll-parity.mjs',
  'punchcard-parity.mjs',
  'scope-parity.mjs',
  'spectrum-parity.mjs',
  'spiral-parity.mjs',
  'pitchwheel-parity.mjs',
  'animate-parity.mjs',
];

/**
 * Run a tiny module that paints text with the shared helper.
 *
 * @param {Object<string, string>} env - Environment overrides for the child.
 * @returns {object} Spawn result with captured stdout and status.
 */
function paintInChild(env) {
  const script = `import { bold, paint } from ${JSON.stringify(HELPER)};`
    + " process.stdout.write(bold('HEAD') + '|' + paint('nope', 'PLAIN'));";
  return spawnSync(process.execPath, ['--input-type=module', '-e', script], {
    env: { ...process.env, ...env },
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
    name: 'every opt-in wizard uses the shared colour helpers',
    fn() {
      for (const file of WIZARDS) {
        const source = readFileSync(join(ROOT, 'scripts', file), 'utf8');
        assert.ok(source.includes("from './wizard-colors.mjs'"), `${file} imports shared colours`);
        assert.ok(/bold\(|cyan\(|dim\(|green\(|red\(|yellow\(/.test(source), `${file} paints output`);
      }
    },
  },
];
