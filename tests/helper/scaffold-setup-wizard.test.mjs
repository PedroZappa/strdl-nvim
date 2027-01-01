/**
 * Gating specs for the scaffold-setup-wizard catalog and buffers.
 *
 * Checks tier escalation, case shape, rendered buffer contents, selection,
 * JSONL result schema and deterministic --list / --help / TTY behavior from
 * `scripts/scaffold-setup-wizard.mjs`. The human walk never runs here.
 *
 * @module tests.helper.scaffold-setup-wizard
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CASES,
  CHECKLIST_VERSION,
  REPO_ROOT,
  TIERS,
  append_result,
  render_case_buffer,
  select_cases,
} from '../../scripts/scaffold-setup-wizard.mjs';

/**
 * Captured output of a local child-process spawn used by these specs.
 *
 * @typedef {object} SpawnResult
 * @property {number|null} status - Exit status reported by `spawnSync`.
 * @property {string} stdout - Captured standard output.
 * @property {string} stderr - Captured standard error.
 */

/**
 * Manual case shaped as read by this spec.
 *
 * @typedef {object} SetupCaseShape
 * @property {string} id - Stable case identifier.
 * @property {string[]} lines - Fixture lines shown in the rendered buffer.
 * @property {string[]} steps - Manual verification steps.
 * @property {string} tier - Complexity tier.
 * @property {number} complexity - Escalation annotation.
 * @property {string} check - Expected result criterion.
 */

/**
 * Typed alias for the case selector, which accepts partial filter tables.
 *
 * @type {function(object=, object=): Array<SetupCaseShape>}
 */
const selectCases = /** @type {function(object=, object=): Array<SetupCaseShape>} */ (/** @type {unknown} */ (select_cases));

export default [
  {
    name: 'scaffold-setup-wizard tiers escalate from baseline to stress',
    fn() {
      assert.deepEqual(TIERS.map((tier) => tier.id), ['T1', 'T2', 'STRESS']);
      assert.equal(CASES.length, 12, 'twelve setup cases exist');
      assert.equal(new Set(CASES.map((item) => item.id)).size, CASES.length);
      let previousTier = -1;
      let previousStep = 0;
      let previousComplexity = 0;
      for (const testCase of CASES) {
        const tier = TIERS.map((item) => item.id).indexOf(testCase.tier);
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
      assert.equal(CASES[CASES.length - 1].tier, 'STRESS', 'stress runs last');
    },
  },
  {
    name: 'scaffold-setup cases cover float entry, presets, names, edges and stress',
    fn() {
      for (const testCase of CASES) {
        assert.ok(testCase.lines.length > 0, `${testCase.id} has a fixture`);
        assert.ok(testCase.steps.length >= 2, `${testCase.id} has numbered steps`);
        assert.ok(testCase.check.length > 0, `${testCase.id} has a check`);
        const text = render_case_buffer(testCase);
        for (const line of testCase.lines) {
          assert.ok(text.includes(line), `${testCase.id} keeps fixture line ${line}`);
        }
        for (const step of testCase.steps) {
          assert.ok(text.includes(step), `${testCase.id} shows step ${step}`);
        }
        assert.ok(text.includes(`// CASE ${testCase.id}`), `${testCase.id} is labelled`);
        assert.ok(text.includes(`// Check: ${testCase.check}`), `${testCase.id} shows its check`);
        assert.ok(text.includes('docs/SCAFFOLD_SETUP_MANUAL.md'), `${testCase.id} links the procedure`);
        assert.ok(text.includes(`--only ${testCase.id} --run`), `${testCase.id} offers a focused rerun`);
        assert.ok(text.includes(':StrdlScaffoldWizard'), `${testCase.id} names the command`);
      }
      const joined = CASES.map((item) => item.steps.join(' ')).join(' ');
      for (const needle of ['Press ENTER', 'How many instrument presets?', 'Done',
        'How many sections?', 'intro1', 'duplicate', 'custom', 'bundled',
        '<Esc>', 'eight', 'five', 'undo']) {
        assert.ok(joined.includes(needle), `walk covers ${needle}`);
      }
      const byId = new Map(CASES.map((item) => [item.id, item]));
      assert.ok(byId.has('SS001-direct-float-entry'), 'direct float case exists');
      assert.ok(byId.has('SS010-five-presets-eight-sections'), 'combined stress case exists');
      assert.ok(byId.has('SS011-repeated-runs-and-undo'), 'churn stress case exists');
    },
  },
  {
    name: 'scaffold-setup selector honors only, tier and resume',
    fn() {
      assert.deepEqual(selectCases({ only: 'SS002' }).map((item) => item.id),
        ['SS002-single-preset-default-sections']);
      assert.deepEqual(selectCases({ tier: 'T1' }).map((item) => item.id),
        ['SS001-direct-float-entry', 'SS002-single-preset-default-sections',
          'SS003-multiple-presets-across-sections']);
      assert.equal(selectCases({ tier: 'STRESS' }).length, 3);
      assert.deepEqual(selectCases({ resume: true }, new Set(['SS001-direct-float-entry']))
        .map((item) => item.id), CASES.slice(1).map((item) => item.id));
      assert.throws(() => selectCases({ only: 'missing' }), /no case matches --only/);
      assert.throws(() => selectCases({ tier: 'missing' }), /no case matches --tier/);
    },
  },
  {
    name: 'scaffold-setup appends a versioned JSONL verdict line',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-scaffold-setup-spec-'));
      const file = join(dir, 'results.jsonl');
      try {
        append_result(file, { case_id: 'SS001-direct-float-entry', status: 'pass' });
        append_result(file, { case_id: 'SS008-cancel-at-any-prompt', status: 'fail', note: 'stale float' });
        const lines = readFileSync(file, 'utf8').trim().split('\n').map((line) => JSON.parse(line));
        assert.equal(lines.length, 2, 'two records were appended');
        for (const line of lines) {
          assert.equal(line.version, CHECKLIST_VERSION, 'version is stamped');
          assert.ok(!Number.isNaN(Date.parse(line.at)), 'timestamp is ISO-8601');
        }
        assert.equal(lines[0].case_id, 'SS001-direct-float-entry');
        assert.equal(lines[1].note, 'stale float');
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'scaffold-setup --list and --help are deterministic and --run guards TTY',
    fn() {
      const script = join(REPO_ROOT, 'scripts/scaffold-setup-wizard.mjs');
      const listed = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--list'], { encoding: 'utf8' }));
      assert.equal(listed.status, 0, '--list succeeds');
      for (const testCase of CASES) {
        assert.ok(listed.stdout.includes(testCase.id), `${testCase.id} is listed`);
      }
      assert.ok(listed.stdout.indexOf('SS001-direct-float-entry')
        < listed.stdout.indexOf('SS011-repeated-runs-and-undo'), 'cases are listed in walk order');
      const helped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--help'], { encoding: 'utf8' }));
      assert.equal(helped.status, 0, '--help succeeds');
      for (const flag of ['--run', '--list', '--no-launch', '--resume', '--only', '--tier', '--results']) {
        assert.ok(helped.stdout.includes(flag), `help lists ${flag}`);
      }
      assert.ok(helped.stdout.includes('docs/SCAFFOLD_SETUP_MANUAL.md'), 'help links the procedure');
      const piped = /** @type {SpawnResult} */ (spawnSync(process.execPath, [script, '--run'], { encoding: 'utf8' }));
      assert.notEqual(piped.status, 0, '--run refuses piped stdin');
      assert.ok(piped.stderr.includes('--run needs an interactive terminal'), 'TTY failure is loud');
    },
  },
];
