/**
 * Structural gate for the opt-in pitchwheel parity catalog.
 *
 * @module tests.helper.pitchwheel-parity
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
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  render_case_buffer,
  result_files,
  select_cases,
} from '../../scripts/pitchwheel-parity.mjs';
import { pitchwheelOptions } from '../../runtime-helper/public/pitchwheel-options.mjs';

// How to test the buffers these cases render:
//   shell: make pitchwheel-parity
//          node scripts/pitchwheel-parity.mjs --only N002 --run       (one case)
//          node scripts/pitchwheel-parity.mjs --tier T2 --run          (one tier)
//          node scripts/pitchwheel-parity.mjs --list                   (case ids)
//   nvim:  the wizard's session starts the runtime and evaluates the buffer once.
//          :StrdlEval            re-evaluate this buffer
//          :StrdlStart           start a set only for the live rotation case
//          :StrdlVisual off      clear inline frames
//          :StrdlVisual on       restore inline frames
//          :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support
//          :q                    return to the wizard and record the verdict
//   Full procedure: docs/PITCHWHEEL_PARITY_MANUAL.md (opt-in; never part of make check/verify).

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
    name: 'pitchwheel-parity thickness case uses a large web-REPL width',
    fn() {
      const testCase = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'N014-thickness')));
      assert.ok(testCase, 'N014 exists');
      const options = JSON.parse(/** @type {string} */ (testCase.lines[0]
        .match(/\._pitchwheel\((\{.*\})\)/)?.[1])
        .replace(/([A-Za-z_]\w*)\s*:/g, '"$1":'));
      assert.equal(options.thickness, 55, 'the case exercises a large stroke width');
      assert.equal(/** @type {{thickness: number}} */ (pitchwheelOptions(options)).thickness, 55,
        'the helper forwards that width to the pinned painter');
      assert.ok(testCase.steps.some((step) => /web REPL/.test(step)),
        'the case asks the operator to compare with the web REPL');
    },
  },
  {
    name: 'pitchwheel-parity catalog escalates through tiers and ends in stress',
    fn() {
      const order = TIERS.map((tier) => tier.id);
      assert.deepEqual(order, ['T1', 'T2', 'T3', 'T4', 'T5', 'STRESS']);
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
          assert.ok(testCase.step > previousStep, `${testCase.id} step increases inside its tier`);
        }
        assert.ok(testCase.complexity > previousComplexity, `${testCase.id} complexity increases`);
        previousTier = tier;
        previousStep = testCase.step;
        previousComplexity = testCase.complexity;
      }

      const stress = CASES.filter((item) => item.tier === 'STRESS');
      assert.ok(stress.length >= 3, 'stress tier has multiple cases');
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
      assert.ok(stress.every((item) => item.complexity > Math.max(
        ...CASES.filter((other) => other.tier !== 'STRESS').map((other) => other.complexity),
      )), 'every stress case is more complex than every earlier case');
    },
  },
  {
    name: 'pitchwheel-parity cases carry a pattern, steps, and a check',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has pattern lines`);
        for (const line of testCase.lines) {
          assert.doesNotMatch(line, /gain\s*\(/,
            `${testCase.id} keeps arms fully opaque without a gain modifier`);
        }
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has manual steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check criterion`);
        assert.ok(TIERS.some((tier) => tier.id === testCase.tier), `${testCase.id} tier is declared`);
        const code = testCase.lines.join('\n');
        if (testCase.id === 'N001-empty') {
          assert.doesNotMatch(code, /_\w+\s*\(/, 'negative case has no graphics call');
        } else {
          assert.match(code, /_pitchwheel\s*\(/, `${testCase.id} exercises the _pitchwheel`);
        }
      }
      const negative = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'N001-empty')));
      assert.ok(negative.steps.some((step) => step.includes('zero inline images')),
        'negative case asks for a zero-image check');
      assert.ok(CASES.some((item) => item.steps.some((step) => step.includes('no audio grant'))),
        'a baseline case is explicit about the missing audio grant');
      assert.ok(CASES.some((item) => item.id === 'N030-two-wheels'),
        'multiple pitchwheels are covered');
      assert.ok(CASES.some((item) => item.id === 'N022-invalid-values'),
        'the id no-op and invalid values are covered');
      assert.ok(CASES.some((item) => item.id === 'N021-all-options'),
        'all options on one call are covered');
    },
  },
  {
    name: 'pitchwheel-parity buffers show the case, steps, check and exact pattern',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const firstCodeLine = text.split('\n').find((line) => line.trim() !== '');
        assert.equal(firstCodeLine, testCase.lines[0],
          `${testCase.id} keeps its pattern on the first visible line`);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(`Tier ${testCase.tier}`), `${testCase.id} tier is shown`);
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/PITCHWHEEL_PARITY_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes('// Commands to test this buffer:'), `${testCase.id} documents the test commands`);
        assert.ok(text.includes(':StrdlEval'), `${testCase.id} lists :StrdlEval`);
        assert.ok(text.includes(':StrdlVisual off') && text.includes(':StrdlVisual on'),
          `${testCase.id} lists both visual toggle commands`);
        assert.ok(text.includes(':checkhealth strdl'), `${testCase.id} lists the health check`);
        assert.ok(text.includes(`node scripts/pitchwheel-parity.mjs --only ${testCase.id} --run`),
          `${testCase.id} lists its focused shell command`);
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
    name: 'pitchwheel-parity patterns are syntactically balanced',
    fn() {
      for (const testCase of CASES) {
        for (const line of testCase.lines) {
          /**
           * Count occurrences of a character.
           * @param {string} text - Text to scan.
           * @param {string} character - Character to count.
           * @returns {number} Number of occurrences.
           */
          const count = (text, character) => text.split(character).length - 1;
          assert.equal(count(line, '('), count(line, ')'), `${testCase.id}: parentheses balance`);
          assert.equal(count(line, '{'), count(line, '}'), `${testCase.id}: braces balance`);
          assert.equal(count(line, '"') % 2, 0, `${testCase.id}: double quotes pair`);
          assert.equal(count(line, "'") % 2, 0, `${testCase.id}: single quotes pair`);
        }
      }
    },
  },
  {
    name: 'pitchwheel-parity filters select tiers, stress and resumed cases',
    fn() {
      assert.equal(selectCases({}).length, CASES.length);
      assert.deepEqual(
        selectCases({ tier: 'T1' }).map((item) => item.id),
        ['N001-empty', 'N002-baseline'],
      );
      assert.deepEqual(
        selectCases({ stress: true }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'STRESS').map((item) => item.id),
      );
      assert.deepEqual(
        selectCases({ only: 'hapRadius' }).map((item) => item.id),
        ['N015-hapRadius'],
      );
      const passed = new Set(['N001-empty', 'N050-many-notes']);
      const resumed = selectCases({ resume: true }, passed);
      assert.equal(resumed.length, CASES.length - passed.size);
      assert.ok(!resumed.some((item) => passed.has(item.id)));
      assert.throws(() => selectCases({ tier: 'UNKNOWN' }), /no case matches/);
    },
  },
  {
    name: 'pitchwheel-parity --list is deterministic and needs no terminal',
    fn() {
      /**
       * Run a CLI script for its text output.
       * @param {string[]} args - Arguments after the script path.
       * @returns {SpawnResult} Spawn result with stdout, stderr and status.
       */
      const run = (args) => spawnSync(process.execPath,
        [join(REPO_ROOT, 'scripts/pitchwheel-parity.mjs'), ...args], { encoding: 'utf8' });
      const first = run(['--list']);
      assert.equal(first.status, 0, first.stderr);
      const second = run(['--list']);
      assert.equal(first.stdout, second.stdout, 'listing is byte-for-byte stable');
      for (const testCase of CASES) {
        assert.ok(first.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      for (const tier of TIERS) {
        assert.ok(first.stdout.includes(`${tier.id} — ${tier.title}`), `${tier.id} heading is listed`);
      }
      const help = run(['--help']);
      assert.equal(help.status, 0, help.stderr);
      assert.ok(help.stdout.includes('--stress'), 'help documents the stress shortcut');
      assert.equal(CHECKLIST_VERSION, 'strdl/pitchwheel-parity/1');
      assert.ok(typeof result_files === 'function', 'result log reader is exported');
    },
  },
];
