/**
 * Gating specs for the chord-audio parity wizard catalogue and buffers.
 *
 * Checks tier escalation, case shape, voiced chord syntax for the two reported
 * extmarks findings, audible gains, rendered buffers, case filtering and
 * deterministic `--list` / `--help` output. The human Neovim walk is documented
 * in `docs/CHORD_AUDIO_PARITY_MANUAL.md` and never run here; no browser, visible
 * window, LSP server, network access or telemetry is involved.
 *
 * @module tests.helper.chord-audio-parity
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

import {
  CASES, TIERS, render_case_buffer, select_cases, result_files,
} from '../../scripts/chord-audio-parity.mjs';
import { render_probe_script } from '../../scripts/extmarks-wizard.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const SCRIPT = join(ROOT, 'scripts', 'chord-audio-parity.mjs');

/**
 * Run the wizard script synchronously with the given arguments.
 *
 * @param {string[]} args - CLI arguments after the script name.
 * @returns {SpawnResult} `spawnSync` result with `status`, `stdout` and `stderr`.
 */
function run(args) {
  return spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
}

/** Chord-audio parity catalog, syntax, buffers and CLI behavior. */

/**
 * Manual parity case returned by the case selector.
 *
 * Only fields read by this spec are declared; the catalog may carry more.
 *
 * @typedef {object} ParityCase
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Pattern lines shown in the rendered buffer.
 * @property {string[]} steps - Manual check steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Tier complexity annotation.
 * @property {string[]} keys - Evaluated call keys, where applicable.
 * @property {string} check - Expected check criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<ParityCase>}
 */
const selectCases = /** @type {function(object=, object=): Array<ParityCase>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'chord-audio parity catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((tier) => tier.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'T4', 'STRESS']);
      assert.equal(new Set(CASES.map((item) => item.id)).size, CASES.length);
      let previousTier = -1;
      let previousStep = 0;
      let previousComplexity = 0;
      for (const testCase of CASES) {
        const tier = order.indexOf(testCase.tier);
        assert.ok(tier >= 0, `${testCase.id} has a known tier`);
        if (tier > previousTier) {
          previousStep = 0;
        } else {
          assert.equal(tier, previousTier, `${testCase.id} keeps tier order`);
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases in its tier`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'chord-audio cases carry sound, tokens, steps and a check',
    fn() {
      for (const testCase of CASES) {
        const code = testCase.lines.join('\n');
        assert.ok(testCase.lines.length > 0, `${testCase.id} has pattern lines`);
        assert.ok(testCase.sound.length > 0, `${testCase.id} names an expected sound`);
        assert.ok(testCase.expected.length > 0, `${testCase.id} names expected tokens`);
        assert.ok(Array.isArray(testCase.forbidden), `${testCase.id} names forbidden tokens`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has manual steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check criterion`);
        assert.ok(TIERS.some((tier) => tier.id === testCase.tier), `${testCase.id} tier is declared`);
        assert.ok(testCase.expected.every((token) => code.includes(token)),
          `${testCase.id} expected tokens appear in its source`);
        assert.ok(testCase.forbidden.every((token) => !testCase.expected.includes(token)),
          `${testCase.id} forbidden tokens are not expected tokens`);
        assert.ok(testCase.steps.some((step) => /StrdlEval/.test(step)),
          `${testCase.id} asks for a playing set`);
        assert.ok(testCase.steps.some((step) => /StrdlExtmarkProbe/.test(step)),
          `${testCase.id} asks for an extmark probe`);
      }
    },
  },
  {
    name: 'reported chord cases use voicing and an audible gain',
    fn() {
      const direct = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'A003-chord-symbols')));
      const variable = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'A010-chord-variable')));
      assert.ok(direct && variable, 'both reported chord cases exist');
      const directCode = direct.lines.join('\n');
      const variableCode = variable.lines.join('\n');
      assert.equal(directCode, '"<C7 Am7 Dm7 G7>".voicing().s("sawtooth")',
        'the four-chord case voices its symbols');
      assert.equal(variableCode, 'const chords = "<C7 Am7>";\nchords.voicing().s("sawtooth").gain(0.4)',
        'the chord-variable case voices and amplifies its symbols');
      for (const testCase of CASES) {
        const code = testCase.lines.join('\n');
        const noteString = code.match(/\bnote\s*\(\s*"([^"]*)"/);
        if (noteString) {
          assert.ok(!/[A-Ga-g](?:maj|min|dim|aug|m|M)[0-9]*/.test(noteString[1]),
            `${testCase.id} never feeds chord symbols to note()`);
        }
        assert.ok(!code.includes('.gain(0.02)'), `${testCase.id} uses an audible gain`);
      }
    },
  },
  {
    name: 'chord-audio patterns are balanced and fit the helper event cap',
    fn() {
      /**
       * Count occurrences of a character.
       * @param {string} text - Text to scan.
       * @param {string} character - Character to count.
       * @returns {number} Number of occurrences.
       */
      const count = (text, character) => text.split(character).length - 1;
      for (const testCase of CASES) {
        for (const line of testCase.lines) {
          assert.equal(count(line, '('), count(line, ')'), `${testCase.id}: parentheses balance`);
          assert.equal(count(line, '['), count(line, ']'), `${testCase.id}: brackets balance`);
          assert.equal(count(line, '{'), count(line, '}'), `${testCase.id}: braces balance`);
          assert.equal(count(line, '<'), count(line, '>'), `${testCase.id}: angles balance`);
          assert.equal(count(line, '"') % 2, 0, `${testCase.id}: double quotes pair`);
        }
        const repeats = (testCase.lines.join('\n').match(/\*\d+/g) || [])
          .reduce((sum, token) => sum + Number(token.slice(1)), 0);
        assert.ok(repeats * 4 <= 64, `${testCase.id} repeats fit the 64-event window`);
      }
    },
  },
  {
    name: 'chord-audio buffers show sound, tokens, steps, probe and commands',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const firstCodeLine = text.split('\n').find((line) => line.trim() !== '');
        assert.equal(firstCodeLine, testCase.lines[0], `${testCase.id} keeps its pattern first`);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(`Tier ${testCase.tier}`), `${testCase.id} tier is shown`);
        assert.ok(text.includes(`Expected sound: ${testCase.sound}`), `${testCase.id} sound is shown`);
        assert.ok(text.includes(`Expected mark tokens: ${testCase.expected.join(', ')}`),
          `${testCase.id} tokens are shown`);
        assert.ok(text.includes(`Must never mark: ${testCase.forbidden.length > 0 ? testCase.forbidden.join(', ') : 'none'}`),
          `${testCase.id} forbidden tokens are shown`);
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/CHORD_AUDIO_PARITY_MANUAL.md'), `${testCase.id} links the manual`);
        assert.ok(text.includes(':StrdlEval') && text.includes(':StrdlExtmarkProbe'),
          `${testCase.id} lists eval and probe commands`);
        assert.ok(text.includes(`node scripts/chord-audio-parity.mjs --only ${testCase.id} --run`),
          `${testCase.id} lists its focused rerun`);
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step: ${step}`);
        }
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps pattern line: ${line}`);
        }
        assert.ok(text.endsWith('\n'), `${testCase.id} buffer ends with a newline`);
      }
    },
  },
  {
    name: 'chord-audio wizard reuses the extmark probe and visual session',
    fn() {
      const source = readFileSync(SCRIPT, 'utf8');
      assert.ok(source.includes("from './extmarks-wizard.mjs'"), 'probe script is shared');
      assert.ok(source.includes('STRDL_EXTMARKS_PROBE'), 'probe path reaches the session');
      assert.ok(source.includes('scripts/visual-session.sh'), 'session is reused');
      assert.ok(render_probe_script().includes('nvim_buf_get_extmarks'), 'shared probe reads extmarks');
      assert.equal(typeof result_files, 'function', 'result log reader is exported');
    },
  },
  {
    name: 'chord-audio filters select tiers and resumed cases',
    fn() {
      assert.equal(selectCases({}).length, CASES.length);
      for (const tier of TIERS) {
        assert.deepEqual(
          selectCases({ tier: tier.id }).map((item) => item.id),
          CASES.filter((item) => item.tier === tier.id).map((item) => item.id),
        );
      }
      assert.deepEqual(selectCases({ stress: true }).map((item) => item.id), ['A011-dense-line']);
      assert.deepEqual(selectCases({ only: 'A003' }).map((item) => item.id), ['A003-chord-symbols']);
      const resumed = selectCases({ resume: true }, new Set(['A001-plain-notes']));
      assert.equal(resumed.length, CASES.length - 1, 'resume skips passed cases');
      assert.throws(() => selectCases({ tier: 'UNKNOWN' }), /no case matches/);
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/);
    },
  },
  {
    name: 'chord-audio --list and --help are deterministic without a terminal',
    fn() {
      const first = run(['--list']);
      assert.equal(first.status, 0, first.stderr);
      assert.equal(first.stdout, run(['--list']).stdout, 'listing is byte-for-byte stable');
      for (const testCase of CASES) {
        assert.ok(first.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      for (const tier of TIERS) {
        assert.ok(first.stdout.includes(`${tier.id} — ${tier.title}`), `${tier.id} heading is listed`);
      }
      const help = run(['--help']);
      assert.equal(help.status, 0, help.stderr);
      assert.ok(help.stdout.includes('--resume'), 'help documents resume');
      assert.ok(help.stdout.includes('CHORD_AUDIO_PARITY_MANUAL.md'), 'help links the manual');
    },
  },
  {
    name: 'chord-audio case buffers comment out all instructions',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const lines = text.split('\n');
        for (const line of lines) {
          const trimmed = line.trim();
          if (trimmed === '' || trimmed.startsWith('//')) continue;
          assert.ok(testCase.lines.includes(line),
            `${testCase.id} has no uncommented instruction line: ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(lines.some((line) => line.includes(step) && line.trim().startsWith('//')),
            `${testCase.id} comments out step: ${step}`);
        }
      }
    },
  },
];
