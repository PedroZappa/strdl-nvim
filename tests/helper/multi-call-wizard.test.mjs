/**
 * Gating specs for the multi-call-per-line wizard catalogue and buffers.
 *
 * Checks tier escalation and complexity, case shape, expected widget keys,
 * rendered buffer contents, mini-notation syntax balance, tier/stress/resume
 * selection and deterministic `--list` and `--help` output from
 * `scripts/multi-call-wizard.mjs`. Every check is local and deterministic; the
 * human Neovim walk is documented in `docs/MULTI_CALL_MANUAL.md` but never run
 * here, and no browser, visible window, LSP server, network access or telemetry
 * is involved.
 *
 * @module tests.helper.multi-call-wizard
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
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  render_case_buffer,
  result_files,
  select_cases,
} from '../../scripts/multi-call-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make multi-call-wizard
//          node scripts/multi-call-wizard.mjs --only M001 --run       (one case)
//          node scripts/multi-call-wizard.mjs --tier T3 --run         (one tier)
//          node scripts/multi-call-wizard.mjs --list                  (case ids)
//   nvim:  the wizard's session starts the runtime and evaluates the buffer once.
//          :StrdlEval            re-evaluate this buffer
//          :StrdlVisual off/on   clear and restore inline frames
//          :checkhealth strdl    inspect runtime and visual state
//          :q                    return to the wizard and record the verdict
//   Full procedure: docs/MULTI_CALL_MANUAL.md (opt-in; never part of make check/verify).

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
    name: 'multi-call-wizard catalog escalates through tiers and ends in stress',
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
    name: 'multi-call-wizard cases carry several calls, keys, steps and a check',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has pattern lines`);
        const code = testCase.lines.join('\n');
        const calls = code.match(/\._[a-z]+\(/g) || [];
        assert.ok(calls.length >= 2, `${testCase.id} has at least two graphics calls`);
        assert.equal(testCase.keys.length, calls.length,
          `${testCase.id} expects one key per graphics call`);
        assert.ok(testCase.keys.every((key) => /^_[a-z]+:\d+$/.test(key)),
          `${testCase.id} keys are per-occurrence widget keys`);
        assert.equal(new Set(testCase.keys).size, testCase.keys.length,
          `${testCase.id} keys are distinct`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has manual steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check criterion`);
        assert.ok(TIERS.some((tier) => tier.id === testCase.tier), `${testCase.id} tier is declared`);
        assert.doesNotMatch(code, /_animate\(/, `${testCase.id} keeps deferred _animate out`);
      }

      const same = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'M001-two-pianoroll')));
      assert.deepEqual(same.keys, ['_pianoroll:0', '_pianoroll:1'],
        'same-kind calls get distinct occurrence keys');
      const nested = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'M023-nested-add')));
      assert.ok(nested.lines[0].includes('.add('), 'nested call case is covered');
      const stress = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'M051-five-calls')));
      assert.equal(stress.keys.length, 5, 'maximum call count is covered');
    },
  },
  {
    name: 'multi-call-wizard buffers show case, keys, steps, check and commands',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const firstCodeLine = text.split('\n').find((line) => line.trim() !== '');
        assert.equal(firstCodeLine, testCase.lines[0],
          `${testCase.id} keeps its pattern on the first visible line`);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(`Tier ${testCase.tier}`), `${testCase.id} tier is shown`);
        assert.ok(text.includes(`// Expected frames: ${testCase.keys.length}`),
          `${testCase.id} frame count is shown`);
        assert.ok(text.includes(`// Expected widget keys: ${testCase.keys.join(', ')}`),
          `${testCase.id} keys are shown`);
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/MULTI_CALL_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes('// Commands to test this buffer:'), `${testCase.id} documents commands`);
        assert.ok(text.includes(':StrdlEval'), `${testCase.id} lists :StrdlEval`);
        assert.ok(text.includes(':StrdlVisual off') && text.includes(':StrdlVisual on'),
          `${testCase.id} lists both visual toggle commands`);
        assert.ok(text.includes(':checkhealth strdl'), `${testCase.id} lists the health check`);
        assert.ok(text.includes(`node scripts/multi-call-wizard.mjs --only ${testCase.id} --run`),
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
    name: 'multi-call-wizard patterns are syntactically balanced',
    fn() {
      /**
       * Count occurrences of a character in a source string.
       *
       * @param {string} text - Source to inspect.
       * @param {string} character - Single character to count.
       * @returns {number} Number of occurrences.
       */
      const count = (text, character) => text.split(character).length - 1;
      for (const testCase of CASES) {
        const code = testCase.lines.join('\n');
        assert.equal(count(code, '('), count(code, ')'), `${testCase.id}: parentheses balance`);
        assert.equal(count(code, '['), count(code, ']'), `${testCase.id}: brackets balance`);
        assert.equal(count(code, '{'), count(code, '}'), `${testCase.id}: braces balance`);
        assert.equal(count(code, '"') % 2, 0, `${testCase.id}: double quotes pair`);
        assert.equal(count(code, "'") % 2, 0, `${testCase.id}: single quotes pair`);
      }
    },
  },
  {
    name: 'multi-call-wizard filters select tiers, stress and resumed cases',
    fn() {
      assert.equal(selectCases({}).length, CASES.length);
      assert.deepEqual(
        selectCases({ tier: 'T1' }).map((item) => item.id),
        ['M001-two-pianoroll', 'M002-two-punchcard'],
      );
      assert.deepEqual(
        selectCases({ stress: true }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'STRESS').map((item) => item.id),
      );
      assert.deepEqual(
        selectCases({ only: 'two-pianoroll' }).map((item) => item.id),
        ['M001-two-pianoroll'],
      );
      const passed = new Set(['M001-two-pianoroll', 'M050-four-calls']);
      const resumed = selectCases({ resume: true }, passed);
      assert.equal(resumed.length, CASES.length - passed.size);
      assert.ok(!resumed.some((item) => passed.has(item.id)));
      assert.throws(() => selectCases({ tier: 'UNKNOWN' }), /no case matches/);
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/);
    },
  },
  {
    name: 'multi-call-wizard --list is deterministic and needs no terminal',
    fn() {
      /**
       * Run the wizard script synchronously with the given CLI arguments.
       *
       * @param {string[]} args - Arguments for `scripts/multi-call-wizard.mjs`.
       * @returns {SpawnResult} `spawnSync` result with `status`, `stdout` and
       *   `stderr`.
       */
      const run = (args) => spawnSync(process.execPath,
        [join(REPO_ROOT, 'scripts/multi-call-wizard.mjs'), ...args], { encoding: 'utf8' });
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
      assert.ok(help.stdout.includes('--resume'), 'help documents resume');
      assert.equal(CHECKLIST_VERSION, 'strdl/multi-call-wizard/1');
      assert.ok(typeof result_files === 'function', 'result log reader is exported');
    },
  },
  {
    name: 'multi-call-wizard prompt can relaunch the current case',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/multi-call-wizard.mjs'), 'utf8');
      assert.ok(source.includes('[r]elaunch'), 'prompt and help offer relaunch');
      assert.ok(source.includes("answer === 'r'"), 'r is handled');
      assert.ok(source.includes('relaunch_case();'), 'the current case is relaunched');
      assert.ok(source.includes('STRDL_VISUAL_FILE'), 'the case file reaches the session');
    },
  },
];
