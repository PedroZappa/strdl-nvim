/**
 * Gating specs for the piano-roll parity catalogue and rendered buffers.
 *
 * Checks tier escalation and complexity, case shape, rendered buffer contents,
 * syntactic balance, tier/stress/resume selection and deterministic `--list`
 * and `--help` output from the opt-in `scripts/pianoroll-parity.mjs` wizard.
 * Every check is local and deterministic; the manual Neovim visual comparison
 * is documented in `docs/PIANOROLL_PARITY_MANUAL.md` but never run here, and no
 * browser, visible window, LSP server or network access is involved.
 *
 * @module tests.helper.pianoroll-parity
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
} from '../../scripts/pianoroll-parity.mjs';

// How to test the buffers these cases render:
//   shell: make pianoroll-parity
//          node scripts/pianoroll-parity.mjs --only P002 --run       (one case)
//          node scripts/pianoroll-parity.mjs --tier T2 --run          (one tier)
//          node scripts/pianoroll-parity.mjs --list                   (case ids)
//   nvim:  the wizard's session starts the runtime and evaluates the buffer once.
//          :StrdlEval            re-evaluate this buffer
//          :StrdlVisual off      clear inline frames
//          :StrdlVisual on       restore inline frames
//          :StrdlEval            re-evaluate after toggling
//          :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support
//          :q                    return to the wizard and record the verdict
//   Full procedure: docs/PIANOROLL_PARITY_MANUAL.md (opt-in; never part of make check/verify).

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
    name: 'pianoroll-parity catalog escalates through tiers and ends in stress',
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
    name: 'pianoroll-parity cases carry a pattern, steps, and a check',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has pattern lines`);
        for (const line of testCase.lines) {
          assert.doesNotMatch(line, /gain\s*\(/,
            `${testCase.id} keeps notes fully opaque without a gain modifier`);
        }
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has manual steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check criterion`);
        assert.ok(TIERS.some((tier) => tier.id === testCase.tier), `${testCase.id} tier is declared`);
        const code = testCase.lines.join('\n');
        if (testCase.id === 'P001-empty') {
          assert.doesNotMatch(code, /_\w+\s*\(/, 'negative case has no graphics call');
        } else {
          assert.match(code, /_pianoroll\s*\(/, `${testCase.id} exercises the piano roll`);
        }
      }
      const negative = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'P001-empty')));
      assert.ok(negative.steps.some((step) => step.includes('zero inline images')),
        'negative case asks for a zero-image check');
      for (const testCase of CASES) {
        for (const line of testCase.lines.filter((item) => item.includes('_pianoroll('))) {
          assert.match(line, /fill:\s*[01]/, `${testCase.id} sets an explicit fill value`);
          assert.match(line, /strokeActive:\s*1/, `${testCase.id} strokes notes`);
          assert.match(line, /fillActive:\s*false/, `${testCase.id} leaves the active note outlined`);
          assert.match(line, /active:\s*"#ffdd00"/, `${testCase.id} uses the bright active colour`);
        }
      }
    },
  },
  {
    name: 'pianoroll-parity cases fit the helper four-cycle event cap',
    fn() {
      // The hidden page emits at most 256 events across its four-cycle query
      // window, so up to 64 notes per cycle keep both their frame and their
      // source-highlight extmarks. P050 must actually exceed the old 16-note
      // boundary so a future cap regression is caught by the operator walk.
      for (const testCase of CASES) {
        const match = testCase.lines.join('\n').match(/note\("([^"]*)"\)/);
        if (!match) continue;
        const notes = match[1].split(/\s+/).filter((token) => /^[a-gA-G][#b]?-?\d+$/.test(token));
        assert.ok(notes.length <= 64,
          `${testCase.id} has ${notes.length} notes inside the 64-per-cycle cap`);
      }
      const dense = /** @type {ParityCase} */ (/** @type {unknown} */ (CASES.find((item) => item.id === 'P050-many-notes')));
      const denseNotes = /** @type {string} */ (dense.lines[0].match(/note\("([^"]*)"\)/)?.[1]).split(/\s+/).length;
      assert.ok(denseNotes > 16, 'P050 exceeds the old 16-note boundary');
      assert.ok(dense.steps.some((step) => /18 notes/.test(step)),
        'P050 asks for marks on all 18 notes');
    },
  },
  {
    name: 'pianoroll-parity buffers show the case, steps, check and exact pattern',
    fn() {
      for (const testCase of CASES) {
        const text = render_case_buffer(testCase);
        const firstCodeLine = text.split('\n').find((line) => line.trim() !== '');
        assert.equal(firstCodeLine, testCase.lines[0],
          `${testCase.id} keeps its pattern on the first visible line`);
        assert.ok(text.includes(`CASE ${testCase.id}`), `${testCase.id} is shown`);
        assert.ok(text.includes(`Tier ${testCase.tier}`), `${testCase.id} tier is shown`);
        assert.ok(text.includes(testCase.check), `${testCase.id} check is shown`);
        assert.ok(text.includes('docs/PIANOROLL_PARITY_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes('// Commands to test this buffer:'), `${testCase.id} documents the test commands`);
        assert.ok(text.includes(':StrdlEval'), `${testCase.id} lists :StrdlEval`);
        assert.ok(text.includes(':StrdlVisual off') && text.includes(':StrdlVisual on'),
          `${testCase.id} lists both visual toggle commands`);
        assert.ok(text.includes(':checkhealth strdl'), `${testCase.id} lists the health check`);
        assert.ok(text.includes(`node scripts/pianoroll-parity.mjs --only ${testCase.id} --run`),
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
    name: 'pianoroll-parity patterns are syntactically balanced',
    fn() {
      for (const testCase of CASES) {
        for (const line of testCase.lines) {
          /**
           * Count occurrences of a character in a pattern line.
           *
           * @param {string} text - Pattern line to inspect.
           * @param {string} character - Single character to count.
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
    name: 'pianoroll-parity filters select tiers, stress and resumed cases',
    fn() {
      assert.equal(selectCases({}).length, CASES.length);
      assert.deepEqual(
        selectCases({ tier: 'T1' }).map((item) => item.id),
        ['P001-empty', 'P002-baseline'],
      );
      assert.deepEqual(
        selectCases({ stress: true }).map((item) => item.id),
        CASES.filter((item) => item.tier === 'STRESS').map((item) => item.id),
      );
      assert.deepEqual(
        selectCases({ only: 'hidenegative' }).map((item) => item.id),
        ['P013-hidenegative', 'P022-hidenegative-sparse'],
      );
      const passed = new Set(['P001-empty', 'P050-many-notes']);
      const resumed = selectCases({ resume: true }, passed);
      assert.equal(resumed.length, CASES.length - passed.size);
      assert.ok(!resumed.some((item) => passed.has(item.id)));
      assert.throws(() => selectCases({ tier: 'UNKNOWN' }), /no case matches/);
    },
  },
  {
    name: 'pianoroll-parity --list is deterministic and needs no terminal',
    fn() {
      /**
       * Run the parity script synchronously with the given CLI arguments.
       *
       * @param {string[]} args - Arguments for `scripts/pianoroll-parity.mjs`.
       * @returns {SpawnResult} `spawnSync` result with `status`, `stdout` and
       *   `stderr`.
       */
      const run = (args) => spawnSync(process.execPath,
        [join(REPO_ROOT, 'scripts/pianoroll-parity.mjs'), ...args], { encoding: 'utf8' });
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
      assert.equal(CHECKLIST_VERSION, 'strdl/pianoroll-parity/1');
      assert.ok(typeof result_files === 'function', 'result log reader is exported');
    },
  },
  {
    name: 'pianoroll-parity prompt can relaunch the current case',
    fn() {
      const source = readFileSync(join(REPO_ROOT, 'scripts/pianoroll-parity.mjs'), 'utf8');
      assert.ok(source.includes('[r]elaunch'), 'prompt and help offer relaunch');
      assert.ok(source.includes("answer === 'r'"), 'r is handled');
      assert.ok(source.includes('relaunch_case();'), 'the current case is relaunched');
    },
  },
];
