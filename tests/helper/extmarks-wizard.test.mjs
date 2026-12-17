/**
 * Gating specs for the current-note extmark wizard catalogue and its buffers.
 *
 * Checks tier escalation and complexity, case shape, expected and forbidden
 * token declarations, rendered buffer contents, mini-notation syntax balance,
 * the generated extmark probe, tier/stress/resume selection and deterministic
 * `--list` and `--help` output from `scripts/extmarks-wizard.mjs`. Every check
 * is local and deterministic; the human Neovim walk is documented in
 * `docs/EXTMARKS_MANUAL.md` but never run here, and no browser, visible window,
 * LSP server, network access or telemetry is involved.
 *
 * @module tests.helper.extmarks-wizard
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
  render_probe_script,
  result_files,
  select_cases,
} from '../../scripts/extmarks-wizard.mjs';

// How to test the buffers these cases render:
//   shell: make extmarks-wizard
//          node scripts/extmarks-wizard.mjs --only E004 --run      (one case)
//          node scripts/extmarks-wizard.mjs --tier T4 --run        (one tier)
//          node scripts/extmarks-wizard.mjs --list                 (case ids)
//   nvim:  the wizard's session starts the runtime and evaluates the buffer once.
//          :StrdlExtmarkProbe    print row, columns, token and highlight group
//          :StrdlEval            re-evaluate this buffer
//          :StrdlVisual off/on   clear and restore source decorations
//          :checkhealth strdl    inspect runtime and visual state
//          :q                    return to the wizard and record the verdict
//   Full procedure: docs/EXTMARKS_MANUAL.md (opt-in; never part of make check/verify).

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
    name: 'extmarks-wizard catalog escalates through tiers and ends in stress',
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
    name: 'extmarks-wizard cases carry mini notation, tokens, steps and a check',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has pattern lines`);
        assert.ok(testCase.expected.length > 0, `${testCase.id} names expected tokens`);
        assert.ok(Array.isArray(testCase.forbidden), `${testCase.id} names forbidden tokens`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has manual steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check criterion`);
        assert.ok(TIERS.some((tier) => tier.id === testCase.tier), `${testCase.id} tier is declared`);

        const code = testCase.lines.join('\n');
        assert.match(code, /"(?:[^"\\]|\\.)*"/, `${testCase.id} has a mini-notation string`);
        assert.ok(/\b(?:note|s|stack)\s*\(|\bconst\s+\w+\s*=/.test(code),
          `${testCase.id} places mini notation in a call or variable`);
        assert.ok(testCase.expected.every((token) => code.includes(token)),
          `${testCase.id} expected tokens appear in its source`);
        assert.ok(testCase.expected.every((token) => typeof token === 'string' && token.length > 0),
          `${testCase.id} expected tokens are non-empty strings`);
      }

      const direct = CASES.filter((item) => ['T1', 'T2', 'T3'].includes(item.tier));
      const variables = CASES.filter((item) => item.tier === 'T4');
      assert.ok(direct.length > 0 && variables.length > 0, 'both call and variable cases exist');
      assert.ok(variables.every((item) => item.lines.join('\n').includes('const ')),
        'every variable case declares a variable');
      assert.ok(CASES.some((item) => item.id === 'E004-repeat-count'),
        'the repeat-count regression is covered');
      assert.ok(CASES.some((item) => item.id === 'E053-unicode-duplicate'),
        'the unicode duplicate-line regression is covered');
      const plain = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'E001-plain')));
      assert.ok(plain.steps.some((step) => step.includes('StrdlExtmarkProbe')),
        'the first case asks for an exact extmark probe');
    },
  },
  {
    name: 'extmarks-wizard buffers show case, tokens, steps, check and commands',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const firstCodeLine = text.split('\n').find((line) => line.trim() !== '');
        assert.equal(firstCodeLine, testCase.lines[0],
          `${testCase.id} keeps its pattern on the first visible line`);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(`Tier ${testCase.tier}`), `${testCase.id} tier is shown`);
        assert.ok(text.includes(`Expected mark tokens: ${testCase.expected.join(', ')}`),
          `${testCase.id} lists expected tokens`);
        assert.ok(text.includes(`Must never mark: ${testCase.forbidden.join(', ')}`),
          `${testCase.id} lists forbidden tokens`);
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/EXTMARKS_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes('// Commands to test this buffer:'), `${testCase.id} documents commands`);
        assert.ok(text.includes(':StrdlEval'), `${testCase.id} lists :StrdlEval`);
        assert.ok(text.includes(':StrdlExtmarkProbe'), `${testCase.id} lists the extmark probe`);
        assert.ok(text.includes(':StrdlVisual off') && text.includes(':StrdlVisual on'),
          `${testCase.id} lists both visual toggle commands`);
        assert.ok(text.includes(':checkhealth strdl'), `${testCase.id} lists the health check`);
        assert.ok(text.includes(`node scripts/extmarks-wizard.mjs --only ${testCase.id} --run`),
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
    name: 'extmarks-wizard patterns are syntactically balanced',
    fn() {
      /**
       * Count occurrences of a character in a pattern line.
       *
       * @param {string} text - Pattern line to inspect.
       * @param {string} character - Single character to count.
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
          assert.equal(count(line, "'") % 2, 0, `${testCase.id}: single quotes pair`);
        }
      }
    },
  },
  {
    name: 'extmarks-wizard cases fit the helper four-cycle event cap',
    fn() {
      // The helper emits at most 64 events across a four-cycle query window.
      // Repeats multiply the haps a pattern contributes per cycle, so a sum
      // above 16 drops later tokens before placement is ever tested.
      for (const testCase of CASES) {
        const repeats = (testCase.lines.join('\n').match(/\*\d+/g) || [])
          .reduce((sum, token) => sum + Number(token.slice(1)), 0);
        assert.ok(repeats * 4 <= 64,
          `${testCase.id} repeats (${repeats}) stay inside the 64-event window`);
      }
      const overload = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'E052-repeat-overload')));
      assert.equal(overload.lines[0], 'note("c4*3 e4*3 [g4 b4]*2")',
        'E052 leaves every expected note inside the event cap');
    },
  },
  {
    name: 'extmarks-wizard chord-symbol cases voice chords and stay audible',
    fn() {
      const e021 = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'E021-chord-symbols')));
      const e034 = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'E034-variable-chain')));
      assert.ok(e021 && e034, 'both chord-symbol cases exist');
      const direct = e021.lines.join('\n');
      const chained = e034.lines.join('\n');
      // Strudel's note() regex treats G7 as note G in octave 7 and rejects
      // Cmaj7/Am7 outright, so chord symbols must go through voicing().
      assert.ok(!/\bnote\s*\(\s*["']/.test(direct),
        'E021 does not pass chord symbols to note()');
      assert.match(direct, /\.voicing\(\)/, 'E021 voices its chord symbols');
      assert.match(direct, /\.s\(/, 'E021 has an audible sound');
      assert.ok(!/\bnote\s*\(\s*[A-Za-z_]/.test(chained),
        'E034 does not pass its chord variable to note()');
      assert.match(chained, /\.voicing\(\)/, 'E034 voices its chord variable');
      assert.ok(!chained.includes('.gain(0.02)'), 'E034 gain is audible');
      assert.ok(e021.steps.some((step) => /audib/i.test(step)),
        'E021 asks the operator to confirm sound');
      assert.ok(e034.steps.some((step) => /audib/i.test(step)),
        'E034 asks the operator to confirm sound');
    },
  },
  {
    name: 'extmarks-wizard probe dumps exact source-highlight extmark spans',
    fn() {
      const probe = render_probe_script();
      assert.ok(probe.includes('StrdlExtmarkProbe'), 'probe defines the user command');
      assert.ok(probe.includes('nvim_create_user_command'), 'probe is a user command');
      assert.ok(probe.includes('highlight.PROVIDER'), 'probe reads the source-highlight namespace');
      assert.ok(probe.includes('nvim_buf_get_extmarks'), 'probe reads real extmarks');
      assert.ok(probe.includes('{ details = true }'), 'probe requests extmark details');
      assert.ok(probe.includes('end_col'), 'probe reports the exact end column');
      assert.ok(probe.includes('hl_group'), 'probe reports the highlight group');
      assert.ok(probe.includes('row + 1'), 'probe reports 1-based rows');
      assert.ok(probe.endsWith('\n'), 'probe ends with a newline');
    },
  },
  {
    name: 'extmarks-wizard filters select tiers, stress and resumed cases',
    fn() {
      assert.equal(selectCases({}).length, CASES.length);
      assert.deepEqual(
        selectCases({ tier: 'T1' }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'T1').map((item) => item.id),
      );
      assert.deepEqual(
        selectCases({ stress: true }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'STRESS').map((item) => item.id),
      );
      assert.deepEqual(
        selectCases({ only: 'repeat-overload' }).map((item) => item.id),
        ['E052-repeat-overload'],
      );
      assert.deepEqual(
        selectCases({ only: 'E004' }).map((item) => item.id),
        ['E004-repeat-count'],
      );
      const passed = new Set(['E001-plain', 'E050-dense-line']);
      const resumed = selectCases({ resume: true }, passed);
      assert.equal(resumed.length, CASES.length - passed.size);
      assert.ok(!resumed.some((item) => passed.has(item.id)));
      assert.throws(() => selectCases({ tier: 'UNKNOWN' }), /no case matches/);
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches/);
    },
  },
  {
    name: 'extmarks-wizard --list is deterministic and needs no terminal',
    fn() {
      /**
       * Run the wizard script synchronously with the given CLI arguments.
       *
       * @param {string[]} args - Arguments for `scripts/extmarks-wizard.mjs`.
       * @returns {SpawnResult} `spawnSync` result with `status`, `stdout` and
       *   `stderr`.
       */
      const run = (args) => spawnSync(process.execPath,
        [join(REPO_ROOT, 'scripts/extmarks-wizard.mjs'), ...args], { encoding: 'utf8' });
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
      assert.ok(help.stdout.includes('StrdlExtmarkProbe'), 'help documents the probe');
      assert.equal(CHECKLIST_VERSION, 'strdl/extmarks-wizard/1');
      assert.ok(typeof result_files === 'function', 'result log reader is exported');
    },
  },
  {
    name: 'extmarks-wizard prompt can relaunch the current case',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/extmarks-wizard.mjs'), 'utf8');
      assert.ok(source.includes('[r]elaunch'), 'prompt and help offer relaunch');
      assert.ok(source.includes("answer === 'r'"), 'r is handled');
      assert.ok(source.includes('relaunch_case();'), 'the current case is relaunched');
      assert.ok(source.includes('STRDL_EXTMARKS_PROBE'), 'probe path reaches the session');
    },
  },
];
